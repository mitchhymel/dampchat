#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include <cstring>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  FlMethodChannel* clipboard_channel;
  FlMethodChannel* app_channel;
  // The app's window (owned by the application), for "focusWindow".
  GtkWindow* window;
  // Last bounds while neither maximized nor fullscreen, in GDK (logical)
  // pixels, and whether the window is maximized. Saved at shutdown.
  gint x, y, width, height;
  gboolean have_position;
  gboolean maximized;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Where the window's position, size and maximized state are kept between
// runs: $XDG_CONFIG_HOME/dampchat/window.ini.
static gchar* placement_path() {
  return g_build_filename(g_get_user_config_dir(), "dampchat", "window.ini",
                          nullptr);
}

// Smallest window worth restoring; anything smaller is treated as junk.
static const gint kMinRestoredSize = 200;

// Moves (and if needed shrinks) the rectangle so it sits wholly inside the
// work area of a connected monitor: the one it overlaps most, or the
// primary one if it is on none (say its monitor has been unplugged).
static void clamp_to_work_area(GdkDisplay* display, gint* x, gint* y,
                               gint* width, gint* height) {
  GdkRectangle rect = {*x, *y, *width, *height};
  GdkMonitor* best = nullptr;
  gint best_area = 0;
  for (int i = 0; i < gdk_display_get_n_monitors(display); i++) {
    GdkMonitor* monitor = gdk_display_get_monitor(display, i);
    GdkRectangle work, overlap;
    gdk_monitor_get_workarea(monitor, &work);
    if (gdk_rectangle_intersect(&rect, &work, &overlap) &&
        overlap.width * overlap.height > best_area) {
      best = monitor;
      best_area = overlap.width * overlap.height;
    }
  }
  if (best == nullptr) best = gdk_display_get_primary_monitor(display);
  if (best == nullptr && gdk_display_get_n_monitors(display) > 0) {
    best = gdk_display_get_monitor(display, 0);
  }
  if (best == nullptr) return;
  GdkRectangle work;
  gdk_monitor_get_workarea(best, &work);
  *width = MIN(*width, work.width);
  *height = MIN(*height, work.height);
  *x = MAX(work.x, MIN(*x, work.x + work.width - *width));
  *y = MAX(work.y, MIN(*y, work.y + work.height - *height));
}

// Applies the saved placement to |window| before it is first shown.
// Wayland doesn't let apps place their windows, so only the size and
// maximized state take effect there.
static void restore_placement(MyApplication* self, GtkWindow* window) {
  g_autofree gchar* path = placement_path();
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (!g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) {
    return;
  }
  g_autoptr(GError) error = nullptr;
  gint x = g_key_file_get_integer(file, "window", "x", &error);
  gboolean have_position = error == nullptr;
  g_clear_error(&error);
  gint y = g_key_file_get_integer(file, "window", "y", &error);
  have_position = have_position && error == nullptr;
  g_clear_error(&error);
  gint width = g_key_file_get_integer(file, "window", "width", nullptr);
  gint height = g_key_file_get_integer(file, "window", "height", nullptr);
  gboolean maximized =
      g_key_file_get_boolean(file, "window", "maximized", nullptr);
  if (width < kMinRestoredSize || height < kMinRestoredSize) return;

  if (have_position) {
    clamp_to_work_area(gtk_widget_get_display(GTK_WIDGET(window)), &x, &y,
                       &width, &height);
    gtk_window_move(window, x, y);
  }
  gtk_window_set_default_size(window, width, height);
  if (maximized) gtk_window_maximize(window);

  self->x = x;
  self->y = y;
  self->width = width;
  self->height = height;
  self->have_position = have_position;
  self->maximized = maximized;
}

static void save_placement(MyApplication* self) {
  if (self->width < kMinRestoredSize || self->height < kMinRestoredSize) {
    return;
  }
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (self->have_position) {
    g_key_file_set_integer(file, "window", "x", self->x);
    g_key_file_set_integer(file, "window", "y", self->y);
  }
  g_key_file_set_integer(file, "window", "width", self->width);
  g_key_file_set_integer(file, "window", "height", self->height);
  g_key_file_set_boolean(file, "window", "maximized", self->maximized);
  g_autofree gchar* path = placement_path();
  g_autofree gchar* dir = g_path_get_dirname(path);
  g_mkdir_with_parents(dir, 0700);
  g_key_file_save_to_file(file, path, nullptr);
}

// Tracks the window's normal bounds as it moves and resizes.
static gboolean configure_cb(GtkWidget* widget, GdkEventConfigure* event,
                             MyApplication* self) {
  GdkWindow* gdk_window = gtk_widget_get_window(widget);
  GdkWindowState state =
      gdk_window != nullptr ? gdk_window_get_state(gdk_window)
                            : static_cast<GdkWindowState>(0);
  if (state & (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_FULLSCREEN |
               GDK_WINDOW_STATE_TILED | GDK_WINDOW_STATE_ICONIFIED)) {
    return FALSE;
  }
  GtkWindow* window = GTK_WINDOW(widget);
  gtk_window_get_size(window, &self->width, &self->height);
  gtk_window_get_position(window, &self->x, &self->y);
  self->have_position = TRUE;
#ifdef GDK_WINDOWING_WAYLAND
  // Wayland reports 0,0 for every window; don't restore that.
  if (GDK_IS_WAYLAND_DISPLAY(gtk_widget_get_display(widget))) {
    self->have_position = FALSE;
  }
#endif
  return FALSE;
}

static gboolean window_state_cb(GtkWidget* widget,
                                GdkEventWindowState* event,
                                MyApplication* self) {
  if (event->changed_mask & GDK_WINDOW_STATE_MAXIMIZED) {
    self->maximized =
        (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  }
  return FALSE;
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// dampchat/clipboard "writeImage": puts the "png" bytes on the clipboard as
// a picture. Returns false (no confirmation of the system's own).
static FlMethodResponse* write_clipboard_image(FlValue* args) {
  FlValue* png = fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                     ? fl_value_lookup_string(args, "png")
                     : nullptr;
  if (png == nullptr || fl_value_get_type(png) != FL_VALUE_TYPE_UINT8_LIST) {
    return FL_METHOD_RESPONSE(
        fl_method_error_response_new("bad_args", "No image", nullptr));
  }
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
  gboolean written = gdk_pixbuf_loader_write(
      loader, fl_value_get_uint8_list(png), fl_value_get_length(png), nullptr);
  gboolean closed = gdk_pixbuf_loader_close(loader, nullptr);
  GdkPixbuf* pixbuf =
      written && closed ? gdk_pixbuf_loader_get_pixbuf(loader) : nullptr;
  if (pixbuf == nullptr) {
    return FL_METHOD_RESPONSE(fl_method_error_response_new(
        "copy_failed", "Couldn't read the image", nullptr));
  }
  gtk_clipboard_set_image(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD), pixbuf);
  g_autoptr(FlValue) result = fl_value_new_bool(FALSE);
  return FL_METHOD_RESPONSE(fl_method_success_response_new(result));
}

// Answers [method_call] with [value] (taking ownership of it).
static void respond_value(FlMethodCall* method_call, FlValue* value) {
  g_autoptr(FlValue) result = value;
  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  fl_method_call_respond(method_call, response, nullptr);
}

// Whether a list of targets holds copied files: a file manager's Copy
// (text/uri-list, or Nautilus's x-special/gnome-copied-files).
static gboolean targets_include_files(GdkAtom* targets, gint n) {
  if (targets == nullptr) return FALSE;
  if (gtk_targets_include_uri(targets, n)) return TRUE;
  GdkAtom gnome = gdk_atom_intern_static_string("x-special/gnome-copied-files");
  for (gint i = 0; i < n; i++) {
    if (targets[i] == gnome) return TRUE;
  }
  return FALSE;
}

// dampchat/clipboard "hasFiles" / "hasImage": checks the targets the
// clipboard offers without fetching any data. user_data is the method call
// (a reference); the method's name says which check.
static void has_targets_cb(GtkClipboard* clipboard, GdkAtom* targets,
                           gint n, gpointer user_data) {
  g_autoptr(FlMethodCall) method_call = FL_METHOD_CALL(user_data);
  const gchar* name = fl_method_call_get_name(method_call);
  gboolean has = FALSE;
  if (targets != nullptr) {
    has = strcmp(name, "hasFiles") == 0
              ? targets_include_files(targets, n)
              : gtk_targets_include_image(targets, n, FALSE);
  }
  respond_value(method_call, fl_value_new_bool(has));
}

// Adds the local path of each file:// URI in [uris] to [list].
static void add_file_paths(FlValue* list, gchar** uris) {
  for (gchar** uri = uris; uri != nullptr && *uri != nullptr; uri++) {
    if (**uri == '\0') continue;
    g_autofree gchar* path = g_filename_from_uri(*uri, nullptr, nullptr);
    if (path != nullptr) fl_value_append_take(list, fl_value_new_string(path));
  }
}

// Nautilus's own format: "copy" or "cut", then one URI per line.
static void gnome_files_cb(GtkClipboard* clipboard,
                           GtkSelectionData* data, gpointer user_data) {
  g_autoptr(FlMethodCall) method_call = FL_METHOD_CALL(user_data);
  FlValue* list = fl_value_new_list();
  gint length = 0;
  const guchar* bytes =
      data == nullptr ? nullptr : gtk_selection_data_get_data_with_length(data, &length);
  if (bytes != nullptr && length > 0) {
    g_autofree gchar* text =
        g_strndup(reinterpret_cast<const gchar*>(bytes), length);
    g_auto(GStrv) lines = g_strsplit(text, "\n", -1);
    // The first line is the action.
    if (lines[0] != nullptr) add_file_paths(list, lines + 1);
  }
  respond_value(method_call, list);
}

// dampchat/clipboard "readFiles": the local paths of copied files.
static void read_uris_cb(GtkClipboard* clipboard, gchar** uris,
                         gpointer user_data) {
  FlMethodCall* method_call = FL_METHOD_CALL(user_data);
  if (uris == nullptr) {
    // No text/uri-list: try Nautilus's format (passes the reference on).
    gtk_clipboard_request_contents(
        clipboard,
        gdk_atom_intern_static_string("x-special/gnome-copied-files"),
        gnome_files_cb, method_call);
    return;
  }
  FlValue* list = fl_value_new_list();
  add_file_paths(list, uris);
  respond_value(method_call, list);
  g_object_unref(method_call);
}

// What "readImage" found out about the text before asking for the image.
typedef struct {
  FlMethodCall* method_call;
  gboolean has_text;
} ReadImageRequest;

static void read_image_cb(GtkClipboard* clipboard, GdkPixbuf* pixbuf,
                          gpointer user_data) {
  ReadImageRequest* request = static_cast<ReadImageRequest*>(user_data);
  g_autoptr(FlMethodCall) method_call = request->method_call;
  gboolean has_text = request->has_text;
  g_free(request);
  gchar* buffer = nullptr;
  gsize size = 0;
  if (pixbuf == nullptr ||
      !gdk_pixbuf_save_to_buffer(pixbuf, &buffer, &size, "png", nullptr,
                                 nullptr)) {
    respond_value(method_call, fl_value_new_null());
    return;
  }
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(
      map, "png",
      fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(buffer), size));
  fl_value_set_string_take(map, "hasText", fl_value_new_bool(has_text));
  g_free(buffer);
  respond_value(method_call, map);
}

// dampchat/clipboard "readImage": the clipboard's picture as PNG (a
// screenshot, an image copied from a browser), and whether text came with
// it (Office and web pages add pictures of copied text).
static void read_image_targets_cb(GtkClipboard* clipboard, GdkAtom* targets,
                                  gint n, gpointer user_data) {
  FlMethodCall* method_call = FL_METHOD_CALL(user_data);
  if (targets == nullptr || !gtk_targets_include_image(targets, n, FALSE)) {
    respond_value(method_call, fl_value_new_null());
    g_object_unref(method_call);
    return;
  }
  ReadImageRequest* request = g_new0(ReadImageRequest, 1);
  request->method_call = method_call;
  request->has_text = gtk_targets_include_text(targets, n);
  gtk_clipboard_request_image(clipboard, read_image_cb, request);
}

static void clipboard_method_cb(FlMethodChannel* channel,
                                FlMethodCall* method_call,
                                gpointer user_data) {
  const gchar* name = fl_method_call_get_name(method_call);
  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  // These answer later, from GTK's callbacks, which hold a reference.
  if (strcmp(name, "hasFiles") == 0 || strcmp(name, "hasImage") == 0) {
    gtk_clipboard_request_targets(clipboard, has_targets_cb,
                                  g_object_ref(method_call));
    return;
  }
  if (strcmp(name, "readFiles") == 0) {
    gtk_clipboard_request_uris(clipboard, read_uris_cb,
                               g_object_ref(method_call));
    return;
  }
  if (strcmp(name, "readImage") == 0) {
    gtk_clipboard_request_targets(clipboard, read_image_targets_cb,
                                  g_object_ref(method_call));
    return;
  }
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(name, "writeImage") == 0) {
    response = write_clipboard_image(fl_method_call_get_args(method_call));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// dampchat/app "setLauncherBadge" {count, urgent}: the unread count on the
// app's dock/taskbar icon, through the Unity LauncherEntry D-Bus API
// (Ubuntu Dock / Dash to Dock, KDE Plasma's task manager, Plank and
// others). The dock matches us by the desktop file named after the app
// id, so that file has to be installed for anything to show. Count 0
// hides the badge.
static FlMethodResponse* set_launcher_badge(FlValue* args) {
  gint64 count = 0;
  gboolean urgent = FALSE;
  if (fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    FlValue* v = fl_value_lookup_string(args, "count");
    if (v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_INT) {
      count = fl_value_get_int(v);
    }
    v = fl_value_lookup_string(args, "urgent");
    if (v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_BOOL) {
      urgent = fl_value_get_bool(v);
    }
  }
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, &error);
  if (bus == nullptr) {
    return FL_METHOD_RESPONSE(fl_method_error_response_new(
        "no_session_bus", error ? error->message : "No D-Bus session bus",
        nullptr));
  }
  GVariantBuilder props;
  g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&props, "{sv}", "count", g_variant_new_int64(count));
  g_variant_builder_add(&props, "{sv}", "count-visible",
                        g_variant_new_boolean(count > 0));
  g_variant_builder_add(&props, "{sv}", "urgent",
                        g_variant_new_boolean(urgent));
  g_dbus_connection_emit_signal(
      bus, nullptr, "/com/canonical/unity/launcherentry/dampchat",
      "com.canonical.Unity.LauncherEntry", "Update",
      g_variant_new("(sa{sv})", "application://" APPLICATION_ID ".desktop",
                    &props),
      &error);
  if (error != nullptr) {
    return FL_METHOD_RESPONSE(fl_method_error_response_new(
        "dbus_failed", error->message, nullptr));
  }
  return FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
}

static gboolean quit_idle_cb(gpointer user_data) {
  g_application_quit(G_APPLICATION(user_data));
  return G_SOURCE_REMOVE;
}

static void app_method_cb(FlMethodChannel* channel, FlMethodCall* method_call,
                          gpointer user_data) {
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* name = fl_method_call_get_name(method_call);
  if (strcmp(name, "setLauncherBadge") == 0) {
    response = set_launcher_badge(fl_method_call_get_args(method_call));
  } else if (strcmp(name, "closeWindow") == 0) {
    // Quits the app (shutdown saves the window placement), after the
    // reply reaches Dart. Used by the updater before the new version
    // starts.
    g_idle_add(quit_idle_cb, user_data);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(name, "focusWindow") == 0) {
    // A notification was clicked: unminimize and raise the window. Window
    // managers that prevent focus stealing may only mark it urgent.
    GtkWindow* window = MY_APPLICATION(user_data)->window;
    if (window != nullptr) gtk_window_present(window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_default_size(window, 1280, 720);
  // Reopen where the window was last time (first run: the size above).
  restore_placement(self, window);
  g_signal_connect(window, "configure-event", G_CALLBACK(configure_cb), self);
  g_signal_connect(window, "window-state-event", G_CALLBACK(window_state_cb),
                   self);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "dampchat");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_clear_object(&self->clipboard_channel);
  self->clipboard_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "dampchat/clipboard", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->clipboard_channel, clipboard_method_cb, nullptr, nullptr);
  g_clear_object(&self->app_channel);
  self->app_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "dampchat/app",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->app_channel, app_method_cb,
                                            self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  save_placement(self);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->clipboard_channel);
  g_clear_object(&self->app_channel);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
