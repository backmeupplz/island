#include "include/island_tunnel/island_tunnel_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "network.h"
#include "scanner.h"

G_DECLARE_FINAL_TYPE(IslandPreview, island_preview, ISLAND, PREVIEW,
                     FlPixelBufferTexture)

struct _IslandPreview {
  FlPixelBufferTexture parent_instance;
  std::mutex* lock;
  std::vector<uint8_t>* incoming;
  std::vector<uint8_t>* shown;
  uint32_t width;
  uint32_t height;
};

G_DEFINE_TYPE(IslandPreview, island_preview, fl_pixel_buffer_texture_get_type())

static gboolean island_preview_copy_pixels(FlPixelBufferTexture* texture,
                                           const uint8_t** buffer,
                                           uint32_t* width, uint32_t* height,
                                           GError** error) {
  IslandPreview* self = ISLAND_PREVIEW(texture);
  std::lock_guard<std::mutex> held(*self->lock);
  if (self->incoming->empty() && self->shown->empty()) {
    return FALSE;
  }
  if (!self->incoming->empty()) {
    self->shown->swap(*self->incoming);
    self->incoming->clear();
  }
  *buffer = self->shown->data();
  *width = self->width;
  *height = self->height;
  return TRUE;
}

static void island_preview_finalize(GObject* object) {
  IslandPreview* self = ISLAND_PREVIEW(object);
  delete self->lock;
  delete self->incoming;
  delete self->shown;
  G_OBJECT_CLASS(island_preview_parent_class)->finalize(object);
}

static void island_preview_class_init(IslandPreviewClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels =
      island_preview_copy_pixels;
  G_OBJECT_CLASS(klass)->finalize = island_preview_finalize;
}

static void island_preview_init(IslandPreview* self) {
  self->lock = new std::mutex();
  self->incoming = new std::vector<uint8_t>();
  self->shown = new std::vector<uint8_t>();
  self->width = 0;
  self->height = 0;
}

namespace {

constexpr guint kText = 0;
constexpr guint kHint = 1;

gboolean held = FALSE;
guint generation = 0;

GtkClipboard* clipboard() {
  return gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
}

void provide(GtkClipboard*, GtkSelectionData* selection, guint info,
             gpointer data) {
  if (info == kHint) {
    const char hint[] = "secret";
    gtk_selection_data_set(selection, gtk_selection_data_get_target(selection),
                           8, reinterpret_cast<const guchar*>(hint),
                           sizeof(hint) - 1);
  } else {
    gtk_selection_data_set_text(selection, static_cast<const gchar*>(data), -1);
  }
}

void release(GtkClipboard*, gpointer data) {
  gchar* text = static_cast<gchar*>(data);
  memset(text, 0, strlen(text));
  g_free(text);
  held = FALSE;
}

gboolean expire(gpointer data) {
  if (held && GPOINTER_TO_UINT(data) == generation) {
    gtk_clipboard_clear(clipboard());
  }
  return G_SOURCE_REMOVE;
}

void copy_secret(const gchar* text, gint64 seconds) {
  GtkTargetList* list = gtk_target_list_new(nullptr, 0);
  gtk_target_list_add_text_targets(list, kText);
  gtk_target_list_add(list,
                      gdk_atom_intern_static_string("x-kde-passwordManagerHint"),
                      0, kHint);
  gint count = 0;
  GtkTargetEntry* targets = gtk_target_table_new_from_list(list, &count);
  if (gtk_clipboard_set_with_data(clipboard(), targets, count, provide, release,
                                  g_strdup(text))) {
    held = TRUE;
    generation += 1;
    g_timeout_add_seconds(seconds > 0 ? static_cast<guint>(seconds) : 60,
                          expire, GUINT_TO_POINTER(generation));
  }
  gtk_target_table_free(targets, count);
  gtk_target_list_unref(list);
}

FlValue* field(FlValue* arguments, const gchar* name) {
  if (arguments == nullptr ||
      fl_value_get_type(arguments) != FL_VALUE_TYPE_MAP) {
    return nullptr;
  }
  return fl_value_lookup_string(arguments, name);
}

void handle(FlMethodChannel*, FlMethodCall* call, gpointer) {
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(fl_method_call_get_name(call), "copySecret") == 0) {
    FlValue* arguments = fl_method_call_get_args(call);
    FlValue* text = field(arguments, "text");
    FlValue* seconds = field(arguments, "seconds");
    if (text != nullptr && fl_value_get_type(text) == FL_VALUE_TYPE_STRING) {
      copy_secret(fl_value_get_string(text),
                  seconds != nullptr &&
                          fl_value_get_type(seconds) == FL_VALUE_TYPE_INT
                      ? fl_value_get_int(seconds)
                      : 60);
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    } else {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "clipboard", "nothing to copy", nullptr));
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

struct Scanning {
  FlTextureRegistrar* textures = nullptr;
  FlEventChannel* events = nullptr;
  IslandPreview* preview = nullptr;
  std::unique_ptr<island::Camera> camera;
  guint generation = 0;
  std::string last;
};

Scanning scanning;

struct Delivery {
  guint generation;
  IslandPreview* preview;
  std::vector<std::string> codes;
  uint32_t width;
  uint32_t height;
};

gboolean deliver(gpointer data) {
  std::unique_ptr<Delivery> delivery(static_cast<Delivery*>(data));
  if (delivery->generation == scanning.generation &&
      scanning.preview == delivery->preview) {
    fl_texture_registrar_mark_texture_frame_available(
        scanning.textures, FL_TEXTURE(delivery->preview));
    g_autoptr(FlValue) size = fl_value_new_map();
    fl_value_set_string_take(size, "width",
                             fl_value_new_int(delivery->width));
    fl_value_set_string_take(size, "height",
                             fl_value_new_int(delivery->height));
    fl_event_channel_send(scanning.events, size, nullptr, nullptr);
    for (const std::string& code : delivery->codes) {
      if (code == scanning.last) {
        continue;
      }
      scanning.last = code;
      g_autoptr(FlValue) found = fl_value_new_map();
      fl_value_set_string_take(found, "code",
                               fl_value_new_string(code.c_str()));
      fl_event_channel_send(scanning.events, found, nullptr, nullptr);
    }
  }
  g_object_unref(delivery->preview);
  return G_SOURCE_REMOVE;
}

void stop_scanning() {
  scanning.generation += 1;
  if (scanning.camera) {
    scanning.camera->stop();
    scanning.camera.reset();
  }
  if (scanning.preview != nullptr) {
    fl_texture_registrar_unregister_texture(scanning.textures,
                                            FL_TEXTURE(scanning.preview));
    g_object_unref(scanning.preview);
    scanning.preview = nullptr;
  }
  scanning.last.clear();
}

FlMethodResponse* start_scanning() {
  stop_scanning();
  IslandPreview* preview =
      ISLAND_PREVIEW(g_object_new(island_preview_get_type(), nullptr));
  guint generation = scanning.generation;
  auto camera = std::make_unique<island::Camera>(
      [preview, generation](const island::Frame& frame) {
        {
          std::lock_guard<std::mutex> held(*preview->lock);
          preview->incoming->resize(static_cast<size_t>(frame.width) *
                                    frame.height * 4);
          for (int y = 0; y < frame.height; y++) {
            memcpy(preview->incoming->data() +
                       static_cast<size_t>(y) * frame.width * 4,
                   frame.rgba + static_cast<size_t>(y) * frame.stride,
                   static_cast<size_t>(frame.width) * 4);
          }
          preview->width = frame.width;
          preview->height = frame.height;
        }
        g_object_ref(preview);
        g_idle_add(deliver,
                   new Delivery{generation, preview, island::decode(frame),
                                static_cast<uint32_t>(frame.width),
                                static_cast<uint32_t>(frame.height)});
      });
  fl_texture_registrar_register_texture(scanning.textures,
                                        FL_TEXTURE(preview));
  scanning.preview = preview;
  std::string problem;
  if (!camera->start(island::camera_source(), &problem)) {
    stop_scanning();
    return FL_METHOD_RESPONSE(
        fl_method_error_response_new("camera", problem.c_str(), nullptr));
  }
  scanning.camera = std::move(camera);
  g_autoptr(FlValue) started = fl_value_new_map();
  fl_value_set_string_take(
      started, "texture",
      fl_value_new_int(fl_texture_get_id(FL_TEXTURE(preview))));
  return FL_METHOD_RESPONSE(fl_method_success_response_new(started));
}

void handle_scanner(FlMethodChannel*, FlMethodCall* call, gpointer) {
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* name = fl_method_call_get_name(call);
  if (strcmp(name, "start") == 0) {
    response = start_scanning();
  } else if (strcmp(name, "stop") == 0) {
    stop_scanning();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

}

void island_tunnel_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  FlBinaryMessenger* messenger = fl_plugin_registrar_get_messenger(registrar);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* clipboard =
      fl_method_channel_new(messenger, "island/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(clipboard, handle, nullptr, nullptr);
  FlMethodChannel* scanner =
      fl_method_channel_new(messenger, "island/scanner", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(scanner, handle_scanner, nullptr,
                                            nullptr);
  scanning.textures = fl_plugin_registrar_get_texture_registrar(registrar);
  scanning.events = fl_event_channel_new(messenger, "island/scanner/events",
                                         FL_METHOD_CODEC(codec));
  island::watch_network(messenger, FL_METHOD_CODEC(codec));
}
