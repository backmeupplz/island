#include "network.h"

#include <arpa/inet.h>
#include <glib-unix.h>
#include <ifaddrs.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cerrno>
#include <cstring>
#include <set>

namespace island {

namespace {

constexpr guint kSettle = 300;

struct Watching {
  FlEventChannel* events = nullptr;
  int socket = -1;
  guint source = 0;
  guint settle = 0;
  bool sent = false;
  std::vector<std::string> reported;
};

Watching watching;

gboolean publish(gpointer) {
  watching.settle = 0;
  std::vector<std::string> now = addresses();
  if (watching.sent && now == watching.reported) {
    return G_SOURCE_REMOVE;
  }
  watching.sent = true;
  watching.reported = now;
  g_autoptr(FlValue) list = fl_value_new_list();
  for (const std::string& address : now) {
    fl_value_append_take(list, fl_value_new_string(address.c_str()));
  }
  fl_event_channel_send(watching.events, list, nullptr, nullptr);
  return G_SOURCE_REMOVE;
}

void changed() {
  if (watching.settle != 0) {
    g_source_remove(watching.settle);
  }
  watching.settle = g_timeout_add(kSettle, publish, nullptr);
}

gboolean readable(gint socket, GIOCondition, gpointer) {
  char buffer[8192];
  while (recv(socket, buffer, sizeof(buffer), MSG_DONTWAIT) > 0) {
  }
  changed();
  return G_SOURCE_CONTINUE;
}

void stop() {
  if (watching.settle != 0) {
    g_source_remove(watching.settle);
    watching.settle = 0;
  }
  if (watching.source != 0) {
    g_source_remove(watching.source);
    watching.source = 0;
  }
  if (watching.socket >= 0) {
    close(watching.socket);
    watching.socket = -1;
  }
  watching.sent = false;
  watching.reported.clear();
}

FlMethodErrorResponse* on_listen(FlEventChannel*, FlValue*, gpointer) {
  stop();
  int socket = ::socket(AF_NETLINK, SOCK_RAW | SOCK_NONBLOCK | SOCK_CLOEXEC,
                        NETLINK_ROUTE);
  if (socket < 0) {
    return fl_method_error_response_new("network", strerror(errno), nullptr);
  }
  sockaddr_nl local = {};
  local.nl_family = AF_NETLINK;
  local.nl_groups = RTMGRP_LINK | RTMGRP_IPV4_IFADDR | RTMGRP_IPV6_IFADDR |
                    RTMGRP_IPV4_ROUTE | RTMGRP_IPV6_ROUTE;
  if (bind(socket, reinterpret_cast<sockaddr*>(&local), sizeof(local)) != 0) {
    int failure = errno;
    close(socket);
    return fl_method_error_response_new("network", strerror(failure), nullptr);
  }
  watching.socket = socket;
  watching.source = g_unix_fd_add(socket, G_IO_IN, readable, nullptr);
  changed();
  return nullptr;
}

FlMethodErrorResponse* on_cancel(FlEventChannel*, FlValue*, gpointer) {
  stop();
  return nullptr;
}

bool link_local(const sockaddr* address) {
  if (address->sa_family == AF_INET) {
    const auto* inet = reinterpret_cast<const sockaddr_in*>(address);
    return (ntohl(inet->sin_addr.s_addr) >> 16) == 0xa9fe;
  }
  const auto* inet = reinterpret_cast<const sockaddr_in6*>(address);
  return IN6_IS_ADDR_LINKLOCAL(&inet->sin6_addr);
}

}

std::vector<std::string> addresses() {
  ifaddrs* list = nullptr;
  if (getifaddrs(&list) != 0) {
    return {};
  }
  std::set<std::string> found;
  for (ifaddrs* entry = list; entry != nullptr; entry = entry->ifa_next) {
    const sockaddr* address = entry->ifa_addr;
    if (address == nullptr || (entry->ifa_flags & IFF_UP) == 0 ||
        (entry->ifa_flags & IFF_LOOPBACK) != 0 ||
        (address->sa_family != AF_INET && address->sa_family != AF_INET6) ||
        link_local(address)) {
      continue;
    }
    char text[INET6_ADDRSTRLEN] = {};
    const void* raw =
        address->sa_family == AF_INET
            ? static_cast<const void*>(
                  &reinterpret_cast<const sockaddr_in*>(address)->sin_addr)
            : static_cast<const void*>(
                  &reinterpret_cast<const sockaddr_in6*>(address)->sin6_addr);
    if (inet_ntop(address->sa_family, raw, text, sizeof(text)) != nullptr) {
      found.insert(text);
    }
  }
  freeifaddrs(list);
  return {found.begin(), found.end()};
}

void watch_network(FlBinaryMessenger* messenger, FlMethodCodec* codec) {
  watching.events = fl_event_channel_new(messenger, "island/network", codec);
  fl_event_channel_set_stream_handlers(watching.events, on_listen, on_cancel,
                                       nullptr, nullptr);
}

}
