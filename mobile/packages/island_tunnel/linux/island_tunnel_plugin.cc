#include "include/island_tunnel/island_tunnel_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstring>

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

}

void island_tunnel_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar),
                            "island/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, handle, nullptr, nullptr);
}
