#include "window_mode.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

#include <algorithm>
#include <cmath>
#include <string>

namespace {

// Rounded corners on Windows 11; older versions ignore the attribute.
// Redefined in case the Windows SDK is older than version 10.0.22000.0.
constexpr DWORD kCornerPreference = 33;  // DWMWA_WINDOW_CORNER_PREFERENCE
constexpr DWORD kCornersDefault = 0;     // DWMWCP_DEFAULT
constexpr DWORD kCornersRoundSmall = 3;  // DWMWCP_ROUNDSMALL

// Gap between the mini window and the screen's edges, in logical pixels.
constexpr double kMargin = 16;

// The animation's timer and length.
constexpr UINT_PTR kMoveTimer = 0x6754;
constexpr double kMoveMs = 240;

std::optional<double> NumberArg(const flutter::EncodableMap& args,
                                const char* key) {
  auto it = args.find(flutter::EncodableValue(std::string(key)));
  if (it == args.end()) return std::nullopt;
  if (auto d = std::get_if<double>(&it->second)) return *d;
  if (auto i = std::get_if<int32_t>(&it->second)) return *i;
  if (auto l = std::get_if<int64_t>(&it->second)) {
    return static_cast<double>(*l);
  }
  return std::nullopt;
}

void SetCorners(HWND window, DWORD preference) {
  DwmSetWindowAttribute(window, kCornerPreference, &preference,
                        sizeof(preference));
}

flutter::EncodableValue RectValue(const RECT& r) {
  return flutter::EncodableValue(flutter::EncodableList{
      flutter::EncodableValue(static_cast<double>(r.left)),
      flutter::EncodableValue(static_cast<double>(r.top)),
      flutter::EncodableValue(static_cast<double>(r.right)),
      flutter::EncodableValue(static_cast<double>(r.bottom)),
  });
}

flutter::EncodableValue Str(const char* key) {
  return flutter::EncodableValue(std::string(key));
}

}  // namespace

WindowMode::WindowMode(flutter::BinaryMessenger* messenger, HWND window,
                       HWND view)
    : window_(window), view_(view) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "glasstask/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    Handle(call, std::move(result));
  });
}

void WindowMode::Handle(
    const flutter::MethodCall<flutter::EncodableValue>& call, Result result) {
  const std::string& method = call.method_name();
  if (method == "enterMini") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    std::optional<double> width, height, x, y;
    if (args != nullptr) {
      width = NumberArg(*args, "width");
      height = NumberArg(*args, "height");
      x = NumberArg(*args, "x");
      y = NumberArg(*args, "y");
    }
    if (!width || !height) {
      result->Error("bad-arguments", "enterMini needs width and height");
      return;
    }
    std::optional<POINT> at;
    if (x && y) {
      at = POINT{static_cast<LONG>(std::lround(*x)),
                 static_cast<LONG>(std::lround(*y))};
    }
    auto change = EnterMini(*width, *height, at);
    if (change) {
      result->Success(flutter::EncodableValue(*change));
    } else {
      result->Success(flutter::EncodableValue(false));
    }
  } else if (method == "exitMini") {
    auto change = ExitMini();
    if (change) {
      result->Success(flutter::EncodableValue(*change));
    } else {
      result->Success();
    }
  } else if (method == "animate") {
    // Answered once the window has arrived.
    Animate(std::move(result));
  } else if (method == "startDrag") {
    // Answered first: the move below runs until the button is released.
    result->Success();
    StartDrag();
  } else {
    result->NotImplemented();
  }
}

RECT WindowMode::ClientRectOnScreen() const {
  RECT client = {};
  GetClientRect(window_, &client);
  POINT top_left = {client.left, client.top};
  POINT bottom_right = {client.right, client.bottom};
  ClientToScreen(window_, &top_left);
  ClientToScreen(window_, &bottom_right);
  return {top_left.x, top_left.y, bottom_right.x, bottom_right.y};
}

std::optional<flutter::EncodableMap> WindowMode::EnterMini(
    double width, double height, std::optional<POINT> at) {
  if (mini_ || move_ != Move::kNone) return std::nullopt;
  placement_.length = sizeof(WINDOWPLACEMENT);
  if (!GetWindowPlacement(window_, &placement_)) return std::nullopt;
  style_ = GetWindowLongPtr(window_, GWL_STYLE) & ~(WS_MAXIMIZE | WS_MINIMIZE);
  full_client_ = ClientRectOnScreen();

  HMONITOR monitor = MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST);
  const double scale = FlutterDesktopGetDpiForMonitor(monitor) / 96.0;
  const int w = static_cast<int>(std::lround(width * scale));
  const int h = static_cast<int>(std::lround(height * scale));
  const int margin = static_cast<int>(std::lround(kMargin * scale));

  // Where it was last, if that is still on a screen (screens change);
  // otherwise the top right corner of the screen the window is on.
  POINT position;
  RECT wanted = {0, 0, w, h};
  if (at) {
    wanted = {at->x, at->y, at->x + w, at->y + h};
  }
  if (at && MonitorFromRect(&wanted, MONITOR_DEFAULTTONULL) != nullptr) {
    position = *at;
  } else {
    MONITORINFO info = {sizeof(MONITORINFO)};
    GetMonitorInfo(monitor, &info);
    position = {info.rcWork.right - w - margin, info.rcWork.top + margin};
  }

  // The frame goes, and the window becomes just its content area: nothing
  // on the screen moves yet. Without WS_MAXIMIZE, Windows doesn't take the
  // small window for maximised (and "restore" it to its full size as soon
  // as it is dragged); the placement above remembers that it was.
  SetWindowLongPtr(window_, GWL_STYLE,
                   (style_ & ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZEBOX)) |
                       WS_POPUP);
  SetWindowPos(window_, HWND_TOPMOST, full_client_.left, full_client_.top,
               full_client_.right - full_client_.left,
               full_client_.bottom - full_client_.top,
               SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  mini_ = true;
  move_ = Move::kEnter;
  from_ = full_client_;
  to_ = {position.x, position.y, position.x + w, position.y + h};
  return flutter::EncodableMap{
      {Str("from"), RectValue(from_)},
      {Str("to"), RectValue(to_)},
  };
}

std::optional<flutter::EncodableMap> WindowMode::ExitMini() {
  if (!mini_ || move_ != Move::kNone) return std::nullopt;
  RECT mini;
  GetWindowRect(window_, &mini);
  SetCorners(window_, kCornersDefault);
  move_ = Move::kExit;
  from_ = mini;
  // Back to where the full window's content area was.
  to_ = full_client_;
  return flutter::EncodableMap{
      {Str("from"), RectValue(from_)},
      {Str("to"), RectValue(to_)},
      {Str("x"), flutter::EncodableValue(static_cast<double>(mini.left))},
      {Str("y"), flutter::EncodableValue(static_cast<double>(mini.top))},
  };
}

void WindowMode::Animate(Result result) {
  if (move_ == Move::kNone || animate_result_) {
    result->Success();
    return;
  }
  animate_result_ = std::move(result);
  started_ = GetTickCount64();
  SetTimer(window_, kMoveTimer, 10, nullptr);
}

bool WindowMode::HandleMessage(UINT message, WPARAM wparam) {
  if (message != WM_TIMER || wparam != kMoveTimer) return false;
  const double t = std::min(
      1.0, static_cast<double>(GetTickCount64() - started_) / kMoveMs);
  // Eases in and out, so neither end jerks.
  const double e = t < 0.5 ? 4 * t * t * t : 1 - std::pow(-2 * t + 2, 3) / 2;
  auto mix = [e](LONG a, LONG b) {
    return static_cast<int>(std::lround(a + (b - a) * e));
  };
  const int left = mix(from_.left, to_.left);
  const int top = mix(from_.top, to_.top);
  const int right = mix(from_.right, to_.right);
  const int bottom = mix(from_.bottom, to_.bottom);
  SetWindowPos(window_, nullptr, left, top, right - left, bottom - top,
               SWP_NOZORDER | SWP_NOACTIVATE);
  if (t >= 1.0) Finish();
  return true;
}

void WindowMode::Finish() {
  KillTimer(window_, kMoveTimer);
  if (move_ == Move::kEnter) {
    SetCorners(window_, kCornersRoundSmall);
  } else if (move_ == Move::kExit) {
    // The frame comes back and the window goes exactly where it was,
    // maximised again if it was, without drawing the steps in between.
    SendMessage(window_, WM_SETREDRAW, FALSE, 0);
    SetWindowLongPtr(window_, GWL_STYLE, style_);
    SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
    if (placement_.showCmd == SW_SHOWMINIMIZED) {
      placement_.showCmd = SW_SHOWNORMAL;
    }
    SetWindowPlacement(window_, &placement_);
    SendMessage(window_, WM_SETREDRAW, TRUE, 0);
    RedrawWindow(window_, nullptr, nullptr,
                 RDW_ERASE | RDW_FRAME | RDW_INVALIDATE | RDW_ALLCHILDREN);
    mini_ = false;
  }
  move_ = Move::kNone;
  if (animate_result_) {
    auto result = std::move(animate_result_);
    result->Success();
  }
}

void WindowMode::StartDrag() {
  if (!mini_ || move_ != Move::kNone) return;
  // Windows moves the window with the pointer, as if its title bar were
  // dragged, until the button is released.
  POINT start = {0, 0};
  GetCursorPos(&start);
  ReleaseCapture();
  SendMessage(window_, WM_NCLBUTTONDOWN, HTCAPTION,
              MAKELPARAM(start.x, start.y));
  // The view never saw the button go up: tell it, so that Flutter doesn't
  // take the next click for a continued drag.
  POINT cursor;
  if (GetCursorPos(&cursor) && ScreenToClient(view_, &cursor)) {
    PostMessage(view_, WM_LBUTTONUP, 0, MAKELPARAM(cursor.x, cursor.y));
  }
}
