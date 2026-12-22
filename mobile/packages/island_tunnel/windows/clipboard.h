#ifndef ISLAND_TUNNEL_CLIPBOARD_H_
#define ISLAND_TUNNEL_CLIPBOARD_H_

#include <memory>
#include <string>

#include "loop.h"

namespace island {

// Puts a secret on the clipboard, out of its history and its cloud, and takes
// it off again when its time is up or the app goes, unless something else was
// copied since.
class Clipboard {
 public:
  explicit Clipboard(std::shared_ptr<Loop> loop) : loop_(std::move(loop)) {}
  ~Clipboard();

  bool Copy(const std::string& text, UINT seconds);

 private:
  void Expire();

  std::shared_ptr<Loop> loop_;
};

}  // namespace island

#endif
