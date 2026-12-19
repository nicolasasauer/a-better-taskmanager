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
//
// A switch has two steps. "enterMini" and "exitMini" prepare it and answer
// where the window's content area is and where it will be, both in screen
// pixels, so that Flutter can keep its content still on the screen while the
// window grows or shrinks around it. "animate" then moves the window there
// and answers once it has arrived.
class WindowMode {
 public:
  // |window| is the top-level window, |view| the Flutter view inside it.
  WindowMode(flutter::BinaryMessenger* messenger, HWND window, HWND view);

  WindowMode(const WindowMode&) = delete;
  WindowMode& operator=(const WindowMode&) = delete;

  // Handles the top-level window's messages that belong to the mini view
  // (the animation's timer); returns whether it did.
  bool HandleMessage(UINT message, WPARAM wparam);

 private:
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              Result result);

  std::optional<flutter::EncodableMap> EnterMini(double width, double height,
                                                 std::optional<POINT> at);
  std::optional<flutter::EncodableMap> ExitMini();
  void Animate(Result result);
  void Finish();
  void StartDrag();

  // The content area of the window, in screen pixels.
  RECT ClientRectOnScreen() const;

  HWND window_;
  HWND view_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  bool mini_ = false;
  // The full window's style and placement, to restore them, and where its
  // content area was on the screen.
  LONG_PTR style_ = 0;
  WINDOWPLACEMENT placement_ = {sizeof(WINDOWPLACEMENT)};
  RECT full_client_ = {};

  // The prepared or running animation: from and to where, whether it
  // leaves the mini view, since when, and the answer to give at its end.
  enum class Move { kNone, kEnter, kExit };
  Move move_ = Move::kNone;
  RECT from_ = {};
  RECT to_ = {};
  ULONGLONG started_ = 0;
  Result animate_result_;
};

#endif  // RUNNER_WINDOW_MODE_H_
