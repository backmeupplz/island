#include "clipboard.h"

#include <cstring>

namespace island {

namespace {

// Another program may hold the clipboard for a moment, and the app has already
// said that it copied.
bool Open(HWND window) {
  for (int tries = 0; tries < 100; tries++) {
    if (OpenClipboard(window)) {
      return true;
    }
    Sleep(10);
  }
  return false;
}

bool Put(UINT format, const void* bytes, size_t size) {
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, size);
  if (memory == nullptr) {
    return false;
  }
  void* at = GlobalLock(memory);
  if (at == nullptr) {
    GlobalFree(memory);
    return false;
  }
  memcpy(at, bytes, size);
  GlobalUnlock(memory);
  if (SetClipboardData(format, memory) == nullptr) {
    GlobalFree(memory);
    return false;
  }
  return true;
}

bool PutNo(const wchar_t* format) {
  const DWORD no = 0;
  return Put(RegisterClipboardFormatW(format), &no, sizeof(no));
}

}  // namespace

Clipboard::~Clipboard() {
  if (GetClipboardOwner() == loop_->window() && Open(loop_->window())) {
    EmptyClipboard();
    CloseClipboard();
  }
}

bool Clipboard::Copy(const std::string& text, UINT seconds) {
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
  if (size <= 0 || !Open(loop_->window())) {
    return false;
  }
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, wide.data(), size);
  EmptyClipboard();
  // The marks go first: without them the secret would be kept elsewhere.
  const bool copied =
      PutNo(L"ExcludeClipboardContentFromMonitorProcessing") &&
      PutNo(L"CanIncludeInClipboardHistory") &&
      PutNo(L"CanUploadToCloudClipboard") &&
      Put(CF_UNICODETEXT, wide.data(), wide.size() * sizeof(wchar_t));
  SecureZeroMemory(wide.data(), wide.size() * sizeof(wchar_t));
  CloseClipboard();
  if (copied) {
    loop_->After(kClipboardTimer, seconds * 1000, [this] { Expire(); });
  }
  return copied;
}

void Clipboard::Expire() {
  if (GetClipboardOwner() != loop_->window()) {
    return;
  }
  if (!OpenClipboard(loop_->window())) {
    loop_->After(kClipboardTimer, 1000, [this] { Expire(); });
    return;
  }
  EmptyClipboard();
  CloseClipboard();
}

}  // namespace island
