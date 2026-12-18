#ifndef RUNNER_WINDOW_MODE_H_
#define RUNNER_WINDOW_MODE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// Switches the app's window between the full view and the mini view (a small
// window without a frame that stays on top), for the Dart side's
// NativeWindowMode (lib/src/model/window_mode.dart).
class WindowMode {
 public:
  // |window| is the top-level window, |view| the Flutter view inside it.
  WindowMode(flutter::BinaryMessenger* messenger, HWND window, HWND view);

  WindowMode(const WindowMode&) = delete;
  WindowMode& operator=(const WindowMode&) = delete;

 private:
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                  result);

  bool EnterMini(double width, double height, std::optional<POINT> at);
  std::optional<POINT> ExitMini();
  void StartDrag();

  HWND window_;
  HWND view_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  bool mini_ = false;
  // The full window's style and placement, to restore them.
  LONG_PTR style_ = 0;
  WINDOWPLACEMENT placement_ = {sizeof(WINDOWPLACEMENT)};
};

#endif  // RUNNER_WINDOW_MODE_H_
