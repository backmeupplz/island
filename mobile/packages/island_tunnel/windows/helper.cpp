#include "helper.h"

#include <aclapi.h>

namespace island {

namespace {

constexpr wchar_t kPipe[] = L"\\\\.\\pipe\\island\\tunnel";
constexpr ULONGLONG kBusyWait = 2000;
constexpr DWORD kBusyEvery = 10;
constexpr DWORD kFrameLimit = 8 << 20;

bool SystemOwns(HANDLE pipe) {
  PSID owner = nullptr;
  PSECURITY_DESCRIPTOR held = nullptr;
  if (GetSecurityInfo(pipe, SE_KERNEL_OBJECT, OWNER_SECURITY_INFORMATION,
                      &owner, nullptr, nullptr, nullptr,
                      &held) != ERROR_SUCCESS) {
    return false;
  }
  const bool owns =
      owner != nullptr && IsWellKnownSid(owner, WinLocalSystemSid) != FALSE;
  LocalFree(held);
  return owns;
}

}  // namespace

std::unique_ptr<Connection> Connection::Open(std::string* problem) {
  const ULONGLONG late = GetTickCount64() + kBusyWait;
  for (;;) {
    // Not GENERIC_WRITE: that asks for the right to serve the pipe too, which
    // the helper keeps to itself. It learns who calls, and cannot act as them.
    HANDLE pipe = CreateFileW(
        kPipe, GENERIC_READ | FILE_WRITE_DATA, 0, nullptr, OPEN_EXISTING,
        FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION,
        nullptr);
    if (pipe != INVALID_HANDLE_VALUE) {
      if (SystemOwns(pipe)) {
        return std::unique_ptr<Connection>(new Connection(pipe));
      }
      CloseHandle(pipe);
      *problem = "the pipe is not the helper's";
      return nullptr;
    }
    const DWORD error = GetLastError();
    if (error != ERROR_PIPE_BUSY || GetTickCount64() > late) {
      *problem = "error " + std::to_string(error);
      return nullptr;
    }
    Sleep(kBusyEvery);
  }
}

Connection::Connection(HANDLE pipe)
    : pipe_(pipe),
      moved_(CreateEventW(nullptr, TRUE, FALSE, nullptr)),
      stopped_(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}

Connection::~Connection() {
  CloseHandle(pipe_);
  CloseHandle(moved_);
  CloseHandle(stopped_);
}

bool Connection::Move(bool write, uint8_t* bytes, DWORD size) {
  while (size > 0) {
    OVERLAPPED overlapped = {};
    overlapped.hEvent = moved_;
    const BOOL begun = write
                           ? WriteFile(pipe_, bytes, size, nullptr, &overlapped)
                           : ReadFile(pipe_, bytes, size, nullptr, &overlapped);
    if (!begun && GetLastError() != ERROR_IO_PENDING) {
      return false;
    }
    const HANDLE either[] = {stopped_, moved_};
    if (WaitForMultipleObjects(2, either, FALSE, INFINITE) !=
        WAIT_OBJECT_0 + 1) {
      CancelIoEx(pipe_, &overlapped);
      DWORD ignored = 0;
      GetOverlappedResult(pipe_, &overlapped, &ignored, TRUE);
      return false;
    }
    DWORD count = 0;
    if (!GetOverlappedResult(pipe_, &overlapped, &count, TRUE) || count == 0) {
      return false;
    }
    bytes += count;
    size -= count;
  }
  return true;
}

bool Connection::Send(const Frame& frame) {
  if (frame.size() > kFrameLimit) {
    return false;
  }
  const auto size = static_cast<DWORD>(frame.size());
  Frame framed = {static_cast<uint8_t>(size >> 24),
                  static_cast<uint8_t>(size >> 16),
                  static_cast<uint8_t>(size >> 8), static_cast<uint8_t>(size)};
  framed.insert(framed.end(), frame.begin(), frame.end());
  return Move(true, framed.data(), static_cast<DWORD>(framed.size()));
}

std::optional<Frame> Connection::Receive() {
  uint8_t header[4] = {};
  if (!Move(false, header, sizeof(header))) {
    return std::nullopt;
  }
  const DWORD size = static_cast<DWORD>(header[0]) << 24 |
                     static_cast<DWORD>(header[1]) << 16 |
                     static_cast<DWORD>(header[2]) << 8 | header[3];
  if (size > kFrameLimit) {
    return std::nullopt;
  }
  Frame frame(size);
  if (!Move(false, frame.data(), size)) {
    return std::nullopt;
  }
  return frame;
}

}  // namespace island
