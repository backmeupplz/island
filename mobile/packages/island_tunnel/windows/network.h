#ifndef ISLAND_TUNNEL_NETWORK_H_
#define ISLAND_TUNNEL_NETWORK_H_

#include <winsock2.h>
#include <ws2ipdef.h>

#include <windows.h>

#include <iphlpapi.h>
#include <netioapi.h>

#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <vector>

#include "loop.h"

namespace island {

// The addresses this machine has, each with its interface's name, now and
// whenever they have changed and settled. An address that went away and came
// back in between counts as a change.
class Network {
 public:
  using Report = std::function<void(const std::vector<std::string>&)>;

  Network(std::shared_ptr<Loop> loop, Report report);
  ~Network();
  Network(const Network&) = delete;
  Network& operator=(const Network&) = delete;

 private:
  static void WINAPI AddressChanged(void* self, PMIB_UNICASTIPADDRESS_ROW row,
                                    MIB_NOTIFICATION_TYPE type);
  static void WINAPI RouteChanged(void* self, PMIB_IPFORWARD_ROW2 row,
                                  MIB_NOTIFICATION_TYPE type);
  static void WINAPI InterfaceChanged(void* self, PMIB_IPINTERFACE_ROW row,
                                      MIB_NOTIFICATION_TYPE type);

  void Changed(uint64_t moved);
  void Settle();
  void Publish();
  std::vector<std::string> Addresses() const;

  std::shared_ptr<Loop> loop_;
  Report report_;
  HANDLE watches_[3] = {};
  // What a posted change checks, as this may be gone when it runs.
  std::shared_ptr<bool> alive_ = std::make_shared<bool>(true);
  std::map<uint64_t, unsigned> generations_;
  std::vector<std::string> reported_;
  bool sent_ = false;
};

}  // namespace island

#endif
