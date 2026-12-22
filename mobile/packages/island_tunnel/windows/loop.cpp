#include "loop.h"

#include <utility>

namespace island {

namespace {

constexpr wchar_t kClass[] = L"ISLAND_TUNNEL_LOOP";
constexpr UINT kPosted = WM_APP;

HMODULE Module() {
  HMODULE module = nullptr;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                         GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                     kClass, &module);
  return module;
}

}  // namespace

Loop::Loop() {
  WNDCLASSW made = {};
  made.lpfnWndProc = Receive;
  made.hInstance = Module();
  made.lpszClassName = kClass;
  RegisterClassW(&made);
  window_ = CreateWindowExW(0, kClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE,
                            nullptr, made.hInstance, nullptr);
  SetWindowLongPtrW(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
}

Loop::~Loop() { Stop(); }

void Loop::Post(Work work) {
  std::lock_guard<std::mutex> held(lock_);
  if (window_ != nullptr) {
    posted_.push_back(std::move(work));
    PostMessageW(window_, kPosted, 0, 0);
  }
}

void Loop::After(UINT_PTR timer, UINT milliseconds, Work work) {
  timers_[timer] = std::move(work);
  SetTimer(window_, timer, milliseconds, nullptr);
}

void Loop::Forget(UINT_PTR timer) {
  KillTimer(window_, timer);
  timers_.erase(timer);
}

void Loop::Stop() {
  HWND window = nullptr;
  std::vector<Work> dropped;
  {
    std::lock_guard<std::mutex> held(lock_);
    std::swap(window, window_);
    dropped.swap(posted_);
  }
  if (window != nullptr) {
    SetWindowLongPtrW(window, GWLP_USERDATA, 0);
    DestroyWindow(window);
  }
  timers_.clear();
}

LRESULT CALLBACK Loop::Receive(HWND window, UINT message, WPARAM wparam,
                               LPARAM lparam) {
  auto* loop =
      reinterpret_cast<Loop*>(GetWindowLongPtrW(window, GWLP_USERDATA));
  if (loop != nullptr && message == kPosted) {
    std::vector<Work> posted;
    {
      std::lock_guard<std::mutex> held(loop->lock_);
      posted.swap(loop->posted_);
    }
    for (const Work& work : posted) {
      work();
    }
    return 0;
  }
  if (loop != nullptr && message == WM_TIMER) {
    KillTimer(window, wparam);
    auto due = loop->timers_.extract(wparam);
    if (!due.empty()) {
      due.mapped()();
    }
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

}  // namespace island
