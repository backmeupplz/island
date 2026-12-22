#include "network.h"

#include <ws2tcpip.h>

#include <algorithm>
#include <utility>

namespace island {

namespace {

constexpr UINT kSettle = 300;

std::string Narrow(const wchar_t* wide) {
  const int size =
      WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr, nullptr);
  if (size <= 1) {
    return "";
  }
  std::string text(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide, -1, text.data(), size, nullptr,
                      nullptr);
  text.resize(size - 1);
  return text;
}

bool LinkLocal(const sockaddr* address) {
  if (address->sa_family == AF_INET) {
    const auto* inet = reinterpret_cast<const sockaddr_in*>(address);
    return (ntohl(inet->sin_addr.s_addr) >> 16) == 0xa9fe;
  }
  const auto* inet = reinterpret_cast<const sockaddr_in6*>(address);
  return IN6_IS_ADDR_LINKLOCAL(&inet->sin6_addr) != 0;
}

}  // namespace

// Windows calls back on threads of its own, so a callback only posts.
Network::Network(std::shared_ptr<Loop> loop, Report report)
    : loop_(std::move(loop)), report_(std::move(report)) {
  NotifyUnicastIpAddressChange(AF_UNSPEC, AddressChanged, this, FALSE,
                               &watches_[0]);
  NotifyRouteChange2(AF_UNSPEC, RouteChanged, this, FALSE, &watches_[1]);
  NotifyIpInterfaceChange(AF_UNSPEC, InterfaceChanged, this, FALSE,
                          &watches_[2]);
  Settle();
}

Network::~Network() {
  for (HANDLE watch : watches_) {
    if (watch != nullptr) {
      CancelMibChangeNotify2(watch);
    }
  }
  loop_->Forget(kNetworkTimer);
}

void WINAPI Network::AddressChanged(void* self, PMIB_UNICASTIPADDRESS_ROW row,
                                    MIB_NOTIFICATION_TYPE type) {
  static_cast<Network*>(self)->Changed(
      row != nullptr && type == MibDeleteInstance ? row->InterfaceLuid.Value
                                                  : 0);
}

void WINAPI Network::RouteChanged(void* self, PMIB_IPFORWARD_ROW2 row,
                                  MIB_NOTIFICATION_TYPE type) {
  if (row != nullptr && row->DestinationPrefix.PrefixLength == 0) {
    static_cast<Network*>(self)->Changed(
        type == MibParameterNotification ? 0 : row->InterfaceLuid.Value);
  }
}

void WINAPI Network::InterfaceChanged(void* self, PMIB_IPINTERFACE_ROW row,
                                      MIB_NOTIFICATION_TYPE type) {
  static_cast<Network*>(self)->Changed(
      row != nullptr && type == MibDeleteInstance ? row->InterfaceLuid.Value
                                                  : 0);
}

void Network::Changed(uint64_t moved) {
  loop_->Post([this, moved, alive = std::weak_ptr<bool>(alive_)] {
    if (alive.expired()) {
      return;
    }
    if (moved != 0) {
      generations_[moved] += 1;
    }
    Settle();
  });
}

void Network::Settle() {
  loop_->After(kNetworkTimer, kSettle, [this] { Publish(); });
}

void Network::Publish() {
  std::vector<std::string> now = Addresses();
  if (sent_ && now == reported_) {
    return;
  }
  sent_ = true;
  reported_ = std::move(now);
  report_(reported_);
}

std::vector<std::string> Network::Addresses() const {
  constexpr ULONG kFlags = GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST |
                           GAA_FLAG_SKIP_DNS_SERVER;
  std::vector<uint8_t> buffer;
  ULONG size = 16 * 1024;
  ULONG read = ERROR_BUFFER_OVERFLOW;
  // The list may grow between two calls.
  for (int tries = 0; tries < 4 && read == ERROR_BUFFER_OVERFLOW; tries++) {
    buffer.resize(size);
    read = GetAdaptersAddresses(
        AF_UNSPEC, kFlags, nullptr,
        reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buffer.data()), &size);
  }
  if (read != ERROR_SUCCESS) {
    return {};
  }
  std::vector<std::string> found;
  for (auto* adapter = reinterpret_cast<PIP_ADAPTER_ADDRESSES>(buffer.data());
       adapter != nullptr; adapter = adapter->Next) {
    if (adapter->OperStatus != IfOperStatusUp ||
        adapter->IfType == IF_TYPE_SOFTWARE_LOOPBACK) {
      continue;
    }
    const auto moved = generations_.find(adapter->Luid.Value);
    const std::string name =
        Narrow(adapter->FriendlyName) + "#" +
        std::to_string(moved == generations_.end() ? 0 : moved->second);
    for (auto* each = adapter->FirstUnicastAddress; each != nullptr;
         each = each->Next) {
      const sockaddr* address = each->Address.lpSockaddr;
      // A new address cannot be sent from until Windows has found it unique.
      if (LinkLocal(address) || (each->DadState != IpDadStatePreferred &&
                                 each->DadState != IpDadStateDeprecated)) {
        continue;
      }
      char text[INET6_ADDRSTRLEN] = {};
      const void* raw =
          address->sa_family == AF_INET
              ? static_cast<const void*>(
                    &reinterpret_cast<const sockaddr_in*>(address)->sin_addr)
              : static_cast<const void*>(
                    &reinterpret_cast<const sockaddr_in6*>(address)
                         ->sin6_addr);
      if (InetNtopA(address->sa_family, raw, text, sizeof(text)) != nullptr) {
        found.push_back(std::string(text) + " " + name);
      }
    }
  }
  std::sort(found.begin(), found.end());
  return found;
}

}  // namespace island
