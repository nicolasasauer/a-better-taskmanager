#include "window_mode.h"

#include <cmath>

namespace {

// Gap between the mini window and the screen's edges, in logical pixels.
constexpr int kMargin = 16;

struct WindowModeState {
  GtkWindow* window;
  FlMethodChannel* channel;
  gulong press_hook;
  // The last button press in the app, to move the window from it.
  GdkEvent* press;
  bool mini;
  // The full window, to restore it.
  bool maximized;
  gint x, y, width, height;
};

void free_state(gpointer data) {
  auto* state = static_cast<WindowModeState*>(data);
  g_signal_remove_emission_hook(
      g_signal_lookup("button-press-event", GTK_TYPE_WIDGET),
      state->press_hook);
  g_clear_pointer(&state->press, gdk_event_free);
  g_clear_object(&state->channel);
  g_free(state);
}

gboolean on_button_press(GSignalInvocationHint* hint, guint n_params,
                         const GValue* params, gpointer data) {
  auto* state = static_cast<WindowModeState*>(data);
  if (n_params < 2) return TRUE;
  auto* event = static_cast<GdkEvent*>(g_value_get_boxed(&params[1]));
  if (event == nullptr || event->type != GDK_BUTTON_PRESS) return TRUE;
  g_clear_pointer(&state->press, gdk_event_free);
  state->press = gdk_event_copy(event);
  return TRUE;  // Keep the hook.
}

bool number_arg(FlValue* args, const char* key, double* out) {
  FlValue* value = fl_value_lookup_string(args, key);
  if (value == nullptr) return false;
  switch (fl_value_get_type(value)) {
    case FL_VALUE_TYPE_FLOAT:
      *out = fl_value_get_float(value);
      return true;
    case FL_VALUE_TYPE_INT:
      *out = static_cast<double>(fl_value_get_int(value));
      return true;
    default:
      return false;
  }
}

bool enter_mini(WindowModeState* state, int width, int height, bool has_at,
                int x, int y) {
  GtkWindow* window = state->window;
  if (state->mini) return true;
  state->maximized = gtk_window_is_maximized(window);
  gtk_window_get_position(window, &state->x, &state->y);
  gtk_window_get_size(window, &state->width, &state->height);
  if (state->maximized) gtk_window_unmaximize(window);

  if (!has_at) {
    // The top right corner of the screen the window is on.
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(window));
    GdkMonitor* monitor =
        gdk_window == nullptr
            ? gdk_display_get_primary_monitor(display)
            : gdk_display_get_monitor_at_window(display, gdk_window);
    if (monitor == nullptr) monitor = gdk_display_get_monitor(display, 0);
    if (monitor != nullptr) {
      GdkRectangle area;
      gdk_monitor_get_workarea(monitor, &area);
      x = area.x + area.width - width - kMargin;
      y = area.y + kMargin;
      has_at = true;
    }
  }

  gtk_window_set_decorated(window, FALSE);
  gtk_window_set_keep_above(window, TRUE);
  gtk_window_resize(window, width, height);
  // Wayland doesn't let apps place their windows; the compositor does.
  if (has_at) gtk_window_move(window, x, y);
  state->mini = true;
  return true;
}

FlValue* exit_mini(WindowModeState* state) {
  if (!state->mini) return fl_value_new_null();
  GtkWindow* window = state->window;
  gint x, y;
  gtk_window_get_position(window, &x, &y);
  gtk_window_set_keep_above(window, FALSE);
  gtk_window_set_decorated(window, TRUE);
  gtk_window_resize(window, state->width, state->height);
  gtk_window_move(window, state->x, state->y);
  if (state->maximized) gtk_window_maximize(window);
  state->mini = false;
  FlValue* at = fl_value_new_map();
  fl_value_set_string_take(at, "x", fl_value_new_float(x));
  fl_value_set_string_take(at, "y", fl_value_new_float(y));
  return at;
}

void start_drag(WindowModeState* state) {
  if (!state->mini || state->press == nullptr) return;
  GdkEventButton* press = &state->press->button;
  gtk_window_begin_move_drag(state->window, static_cast<gint>(press->button),
                             static_cast<gint>(press->x_root),
                             static_cast<gint>(press->y_root), press->time);
  // The window manager has the pointer now, so the view would never see the
  // button go up: tell it, so that Flutter doesn't take the next click for
  // a continued drag.
  GdkEvent* release = gdk_event_copy(state->press);
  release->type = GDK_BUTTON_RELEASE;
  release->button.time = gtk_get_current_event_time();
  gtk_main_do_event(release);
  gdk_event_free(release);
}

void on_method_call(FlMethodChannel* channel, FlMethodCall* call,
                    gpointer data) {
  auto* state = static_cast<WindowModeState*>(data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(method, "enterMini") == 0) {
    double width, height, x = 0, y = 0;
    if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP ||
        !number_arg(args, "width", &width) ||
        !number_arg(args, "height", &height)) {
      response = FL_METHOD_RESPONSE(fl_method_error_response_new(
          "bad-arguments", "enterMini needs width and height", nullptr));
    } else {
      const bool has_at =
          number_arg(args, "x", &x) && number_arg(args, "y", &y);
      const bool changed = enter_mini(
          state, static_cast<int>(std::lround(width)),
          static_cast<int>(std::lround(height)), has_at,
          static_cast<int>(std::lround(x)), static_cast<int>(std::lround(y)));
      g_autoptr(FlValue) result = fl_value_new_bool(changed);
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
    }
  } else if (g_strcmp0(method, "exitMini") == 0) {
    g_autoptr(FlValue) result = exit_mini(state);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(result));
  } else if (g_strcmp0(method, "startDrag") == 0) {
    start_drag(state);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

}  // namespace

void window_mode_register(GtkWindow* window, FlView* view) {
  auto* state = g_new0(WindowModeState, 1);
  state->window = window;
  state->press_hook = g_signal_add_emission_hook(
      g_signal_lookup("button-press-event", GTK_TYPE_WIDGET), 0,
      on_button_press, state, nullptr);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlEngine* engine = fl_view_get_engine(view);
  state->channel =
      fl_method_channel_new(fl_engine_get_binary_messenger(engine),
                            "glasstask/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(state->channel, on_method_call,
                                            state, nullptr);
  // Freed with the window.
  g_object_set_data_full(G_OBJECT(window), "glasstask-window-mode", state,
                         free_state);
}
