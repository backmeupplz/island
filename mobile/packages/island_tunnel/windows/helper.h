#ifndef ISLAND_TUNNEL_HELPER_H_
#define ISLAND_TUNNEL_HELPER_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace island {

using Frame = std::vector<uint8_t>;

// One connection to the helper's pipe (windows/helper), in frames: a length
// in four bytes, the high one first, then as many bytes.
class Connection {
 public:
  // Null, with the problem, when the pipe cannot be opened or is not SYSTEM's.
  static std::unique_ptr<Connection> Open(std::string* problem);

  ~Connection();
  Connection(const Connection&) = delete;
  Connection& operator=(const Connection&) = delete;

  bool Send(const Frame& frame);
  std::optional<Frame> Receive();

  // Ends a call that waits on another thread, and every one after it.
  void Stop() { SetEvent(stopped_); }

 private:
  explicit Connection(HANDLE pipe);
  bool Move(bool write, uint8_t* bytes, DWORD size);

  HANDLE pipe_;
  HANDLE moved_;
  HANDLE stopped_;
};

}  // namespace island

#endif
