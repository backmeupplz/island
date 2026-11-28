#include "scanner.h"

#include <gst/app/gstappsink.h>
#include <gst/video/video.h>
#include <zbar.h>

#include <cstdlib>

namespace island {

std::vector<std::string> decode(const Frame& frame) {
  using namespace zbar;
  std::vector<std::string> found;
  if (frame.width <= 0 || frame.height <= 0) {
    return found;
  }
  std::vector<uint8_t> gray(static_cast<size_t>(frame.width) * frame.height);
  for (int y = 0; y < frame.height; y++) {
    const uint8_t* row = frame.rgba + static_cast<size_t>(y) * frame.stride;
    for (int x = 0; x < frame.width; x++) {
      const uint8_t* point = row + x * 4;
      gray[static_cast<size_t>(y) * frame.width + x] = static_cast<uint8_t>(
          (point[0] * 77 + point[1] * 150 + point[2] * 29) >> 8);
    }
  }
  zbar_image_scanner_t* scanner = zbar_image_scanner_create();
  zbar_image_scanner_set_config(scanner, ZBAR_NONE, ZBAR_CFG_ENABLE, 0);
  zbar_image_scanner_set_config(scanner, ZBAR_QRCODE, ZBAR_CFG_ENABLE, 1);
  zbar_image_t* image = zbar_image_create();
  zbar_image_set_format(image, zbar_fourcc('Y', '8', '0', '0'));
  zbar_image_set_size(image, frame.width, frame.height);
  zbar_image_set_data(image, gray.data(), gray.size(), nullptr);
  if (zbar_scan_image(scanner, image) > 0) {
    for (const zbar_symbol_t* symbol = zbar_image_first_symbol(image);
         symbol != nullptr; symbol = zbar_symbol_next(symbol)) {
      found.emplace_back(zbar_symbol_get_data(symbol),
                         zbar_symbol_get_data_length(symbol));
    }
  }
  zbar_image_destroy(image);
  zbar_image_scanner_destroy(scanner);
  return found;
}

std::string camera_source() {
  const char* chosen = std::getenv("ISLAND_CAMERA");
  return chosen != nullptr && chosen[0] != '\0' ? chosen : "v4l2src";
}

Camera::Camera(Handler handler) : handler_(std::move(handler)) {}

Camera::~Camera() { stop(); }

bool Camera::start(const std::string& source, std::string* problem) {
  stop();
  if (!gst_is_initialized()) {
    gst_init(nullptr, nullptr);
  }
  std::string description =
      source +
      " ! videoconvert ! video/x-raw,format=RGBA ! appsink name=island "
      "emit-signals=true max-buffers=1 drop=true sync=false";
  GError* error = nullptr;
  GstElement* pipeline = gst_parse_launch(description.c_str(), &error);
  if (pipeline == nullptr || error != nullptr) {
    *problem = error != nullptr ? error->message : "the camera cannot be opened";
    g_clear_error(&error);
    if (pipeline != nullptr) {
      gst_object_unref(pipeline);
    }
    return false;
  }
  GstElement* sink = gst_bin_get_by_name(GST_BIN(pipeline), "island");
  g_signal_connect(sink, "new-sample", G_CALLBACK(sample), this);
  gst_object_unref(sink);
  if (gst_element_set_state(pipeline, GST_STATE_PLAYING) ==
      GST_STATE_CHANGE_FAILURE) {
    gst_element_set_state(pipeline, GST_STATE_NULL);
    gst_object_unref(pipeline);
    *problem = "no camera answers";
    return false;
  }
  GstBus* bus = gst_element_get_bus(pipeline);
  GstMessage* failed = gst_bus_timed_pop_filtered(
      bus, GST_SECOND,
      static_cast<GstMessageType>(GST_MESSAGE_ERROR | GST_MESSAGE_ASYNC_DONE));
  gst_object_unref(bus);
  if (failed != nullptr && GST_MESSAGE_TYPE(failed) == GST_MESSAGE_ERROR) {
    GError* reason = nullptr;
    gst_message_parse_error(failed, &reason, nullptr);
    *problem = reason != nullptr ? reason->message : "no camera answers";
    g_clear_error(&reason);
    gst_message_unref(failed);
    gst_element_set_state(pipeline, GST_STATE_NULL);
    gst_object_unref(pipeline);
    return false;
  }
  if (failed != nullptr) {
    gst_message_unref(failed);
  }
  pipeline_ = pipeline;
  return true;
}

void Camera::stop() {
  if (pipeline_ != nullptr) {
    gst_element_set_state(pipeline_, GST_STATE_NULL);
    gst_object_unref(pipeline_);
    pipeline_ = nullptr;
  }
}

GstFlowReturn Camera::sample(GstElement* sink, gpointer data) {
  Camera* camera = static_cast<Camera*>(data);
  GstSample* taken = gst_app_sink_pull_sample(GST_APP_SINK(sink));
  if (taken == nullptr) {
    return GST_FLOW_OK;
  }
  GstVideoInfo info;
  GstBuffer* buffer = gst_sample_get_buffer(taken);
  GstMapInfo map;
  if (gst_video_info_from_caps(&info, gst_sample_get_caps(taken)) &&
      gst_buffer_map(buffer, &map, GST_MAP_READ)) {
    camera->handler_(Frame{GST_VIDEO_INFO_WIDTH(&info),
                           GST_VIDEO_INFO_HEIGHT(&info),
                           GST_VIDEO_INFO_PLANE_STRIDE(&info, 0), map.data});
    gst_buffer_unmap(buffer, &map);
  }
  gst_sample_unref(taken);
  return GST_FLOW_OK;
}

}
