#include <glib.h>

#include <atomic>
#include <cstdio>
#include <string>

#include "scanner.h"

int main(int argc, char** argv) {
  if (argc != 3) {
    std::fprintf(stderr, "usage: %s SOURCE EXPECTED\n", argv[0]);
    return 2;
  }
  std::string expected = argv[2];
  std::atomic<int> frames{0};
  std::atomic<bool> found{false};
  std::atomic<bool> wrong{false};
  island::Camera camera([&](const island::Frame& frame) {
    frames++;
    for (const std::string& code : island::decode(frame)) {
      if (code == expected) {
        found = true;
      } else {
        wrong = true;
      }
    }
  });
  std::string problem;
  if (!camera.start(argv[1], &problem)) {
    std::fprintf(stderr, "the source did not start: %s\n", problem.c_str());
    return 1;
  }
  for (int waited = 0; waited < 100 && !found && !wrong; waited++) {
    g_usleep(100000);
  }
  camera.stop();
  std::printf("frames %d, found %s\n", frames.load(),
              found ? "the code" : "nothing");
  if (wrong) {
    return 1;
  }
  return expected.empty() ? (frames > 0 && !found ? 0 : 1) : (found ? 0 : 1);
}
