#ifndef RUNNER_WINDOW_MODE_H_
#define RUNNER_WINDOW_MODE_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

// Answers the Dart side's NativeWindowMode (lib/src/model/window_mode.dart):
// switches |window| between the full view and the mini view (a small window
// without a frame that stays on top) and moves it with the pointer.
void window_mode_register(GtkWindow* window, FlView* view);

#endif  // RUNNER_WINDOW_MODE_H_
