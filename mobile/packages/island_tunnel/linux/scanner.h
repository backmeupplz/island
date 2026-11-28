#ifndef ISLAND_TUNNEL_SCANNER_H_
#define ISLAND_TUNNEL_SCANNER_H_

#include <gst/gst.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace island {

struct Frame {
  int width;
  int height;
  int stride;
  const uint8_t* rgba;
};

std::vector<std::string> decode(const Frame& frame);

std::string camera_source();

class Camera {
 public:
  using Handler = std::function<void(const Frame&)>;

  explicit Camera(Handler handler);
  ~Camera();

  Camera(const Camera&) = delete;
  Camera& operator=(const Camera&) = delete;

  bool start(const std::string& source, std::string* problem);
  void stop();

 private:
  static GstFlowReturn sample(GstElement* sink, gpointer data);

  Handler handler_;
  GstElement* pipeline_ = nullptr;
};

}

#endif
