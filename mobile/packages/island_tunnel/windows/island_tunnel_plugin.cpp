#include "include/island_tunnel/island_tunnel_plugin.h"

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "network.h"
// network.h goes first: winsock2.h does not follow windows.h.
#include "clipboard.h"
#include "helper.h"
#include "loop.h"

namespace island {

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Call = flutter::MethodCall<EncodableValue>;
using Result = flutter::MethodResult<EncodableValue>;
using Sink = flutter::EventSink<EncodableValue>;
using Refusal = flutter::StreamHandlerError<EncodableValue>;

const EncodableValue* Field(const EncodableValue* arguments, const char* name) {
  const auto* map = std::get_if<EncodableMap>(arguments);
  if (map == nullptr) {
    return nullptr;
  }
  const auto found = map->find(EncodableValue(name));
  return found == map->end() ? nullptr : &found->second;
}

// A call may wait for minutes, on Windows Hello, so each has its own thread
// and its own connection. One the app leaves behind goes with the process,
// and the helper then drops what it asked.
void Exchange(std::shared_ptr<Loop> loop, Frame request,
              std::shared_ptr<Result> result) {
  std::string problem;
  std::optional<Frame> reply;
  std::string code = "nohelper";
  if (const auto connection = Connection::Open(&problem)) {
    code = "tunnel";
    problem = "The island helper closed the connection.";
    if (connection->Send(request)) {
      reply = connection->Receive();
    }
  }
  loop->Post([code, problem, reply = std::move(reply),
              result = std::move(result)] {
    if (reply) {
      result->Success(EncodableValue(*reply));
    } else {
      result->Error(code, problem);
    }
  });
}

// What the helper says after one request, until either side ends it.
struct Following {
  std::unique_ptr<Sink> sink;
  std::shared_ptr<Connection> connection;
  bool ended = false;
};

void Follow(std::shared_ptr<Loop> loop, Frame request,
            std::shared_ptr<Following> following) {
  std::string problem;
  const std::shared_ptr<Connection> connection = Connection::Open(&problem);
  if (connection != nullptr) {
    loop->Post([following, connection] {
      following->connection = connection;
      if (following->ended) {
        connection->Stop();
      }
    });
    if (connection->Send(request)) {
      while (auto frame = connection->Receive()) {
        loop->Post([following, frame = std::move(*frame)] {
          if (!following->ended) {
            following->sink->Success(EncodableValue(frame));
          }
        });
      }
    }
  }
  loop->Post([following] {
    if (!following->ended) {
      following->ended = true;
      following->sink->EndOfStream();
    }
  });
}

class Plugin : public flutter::Plugin {
 public:
  explicit Plugin(flutter::BinaryMessenger* messenger)
      : loop_(std::make_shared<Loop>()),
        clipboard_(std::make_unique<Clipboard>(loop_)) {
    const auto& codec = flutter::StandardMethodCodec::GetInstance();

    copying_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
        messenger, "island/clipboard", &codec);
    copying_->SetMethodCallHandler(
        [this](const Call& call, std::unique_ptr<Result> result) {
          Copy(call, *result);
        });

    helper_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
        messenger, "island/helper", &codec);
    helper_->SetMethodCallHandler(
        [this](const Call& call, std::unique_ptr<Result> result) {
          const auto* request = std::get_if<Frame>(call.arguments());
          if (call.method_name() != "exchange") {
            result->NotImplemented();
          } else if (request == nullptr) {
            result->Error("tunnel", "nothing to ask");
          } else {
            std::thread(Exchange, loop_, *request,
                        std::shared_ptr<Result>(std::move(result)))
                .detach();
          }
        });

    followed_ = std::make_unique<flutter::EventChannel<EncodableValue>>(
        messenger, "island/helper/following", &codec);
    followed_->SetStreamHandler(
        std::make_unique<flutter::StreamHandlerFunctions<EncodableValue>>(
            [this](const EncodableValue* arguments,
                   std::unique_ptr<Sink> sink) -> std::unique_ptr<Refusal> {
              Unfollow();
              const auto* request = std::get_if<Frame>(arguments);
              if (request == nullptr) {
                return std::make_unique<Refusal>("tunnel", "nothing to ask",
                                                 nullptr);
              }
              following_ = std::make_shared<Following>();
              following_->sink = std::move(sink);
              std::thread(Follow, loop_, *request, following_).detach();
              return nullptr;
            },
            [this](const EncodableValue*) -> std::unique_ptr<Refusal> {
              Unfollow();
              return nullptr;
            }));

    networks_ = std::make_unique<flutter::EventChannel<EncodableValue>>(
        messenger, "island/network", &codec);
    networks_->SetStreamHandler(
        std::make_unique<flutter::StreamHandlerFunctions<EncodableValue>>(
            [this](const EncodableValue*,
                   std::unique_ptr<Sink> sink) -> std::unique_ptr<Refusal> {
              network_.reset();
              network_ = std::make_unique<Network>(
                  loop_, [sink = std::shared_ptr<Sink>(std::move(sink))](
                             const std::vector<std::string>& addresses) {
                    sink->Success(EncodableValue(
                        EncodableList(addresses.begin(), addresses.end())));
                  });
              return nullptr;
            },
            [this](const EncodableValue*) -> std::unique_ptr<Refusal> {
              network_.reset();
              return nullptr;
            }));
  }

  ~Plugin() override {
    Unfollow();
    network_.reset();
    clipboard_.reset();
    loop_->Stop();
  }

 private:
  void Copy(const Call& call, Result& result) {
    if (call.method_name() != "copySecret") {
      result.NotImplemented();
      return;
    }
    const auto* text =
        std::get_if<std::string>(Field(call.arguments(), "text"));
    const auto* seconds =
        std::get_if<int32_t>(Field(call.arguments(), "seconds"));
    if (text == nullptr) {
      result.Error("clipboard", "nothing to copy");
    } else if (!clipboard_->Copy(*text, seconds != nullptr && *seconds > 0
                                            ? *seconds
                                            : 60)) {
      result.Error("clipboard", "the clipboard is in use");
    } else {
      result.Success();
    }
  }

  void Unfollow() {
    if (following_ != nullptr) {
      following_->ended = true;
      if (following_->connection != nullptr) {
        following_->connection->Stop();
      }
      following_.reset();
    }
  }

  std::shared_ptr<Loop> loop_;
  std::unique_ptr<Clipboard> clipboard_;
  std::unique_ptr<Network> network_;
  std::shared_ptr<Following> following_;
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> copying_;
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> helper_;
  std::unique_ptr<flutter::EventChannel<EncodableValue>> followed_;
  std::unique_ptr<flutter::EventChannel<EncodableValue>> networks_;
};

}  // namespace

}  // namespace island

void IslandTunnelPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* windows = flutter::PluginRegistrarManager::GetInstance()
                      ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  windows->AddPlugin(std::make_unique<island::Plugin>(windows->messenger()));
}
