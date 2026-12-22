#ifndef ISLAND_TUNNEL_LOOP_H_
#define ISLAND_TUNNEL_LOOP_H_

#include <windows.h>

#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <vector>

namespace island {

// The thread Flutter speaks on, which channels must be answered from. Work is
// posted to it from any thread through a window that is never shown, and is
// dropped once the loop has stopped.
class Loop {
 public:
  using Work = std::function<void()>;

  Loop();
  ~Loop();
  Loop(const Loop&) = delete;
  Loop& operator=(const Loop&) = delete;

  void Post(Work work);

  // The rest is for the loop's own thread. A timer set again starts over.
  void After(UINT_PTR timer, UINT milliseconds, Work work);
  void Forget(UINT_PTR timer);
  void Stop();
  HWND window() const { return window_; }

 private:
  static LRESULT CALLBACK Receive(HWND window, UINT message, WPARAM wparam,
                                  LPARAM lparam);

  std::mutex lock_;
  HWND window_ = nullptr;
  std::vector<Work> posted_;
  std::map<UINT_PTR, Work> timers_;
};

constexpr UINT_PTR kClipboardTimer = 1;
constexpr UINT_PTR kNetworkTimer = 2;

}  // namespace island

#endif
