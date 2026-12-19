#include "window_mode.h"

#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>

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
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "enterMini") {
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args == nullptr) {
      result->Error("bad-arguments", "enterMini needs width and height");
      return;
    }
    auto width = NumberArg(*args, "width");
    auto height = NumberArg(*args, "height");
    auto x = NumberArg(*args, "x");
    auto y = NumberArg(*args, "y");
    if (!width || !height) {
      result->Error("bad-arguments", "enterMini needs width and height");
      return;
    }
    std::optional<POINT> at;
    if (x && y) {
      at = POINT{static_cast<LONG>(std::lround(*x)),
                 static_cast<LONG>(std::lround(*y))};
    }
    result->Success(flutter::EncodableValue(EnterMini(*width, *height, at)));
  } else if (method == "exitMini") {
    auto at = ExitMini();
    if (!at) {
      result->Success();
      return;
    }
    result->Success(flutter::EncodableValue(flutter::EncodableMap{
        {flutter::EncodableValue("x"),
         flutter::EncodableValue(static_cast<double>(at->x))},
        {flutter::EncodableValue("y"),
         flutter::EncodableValue(static_cast<double>(at->y))},
    }));
  } else if (method == "startDrag") {
    // Answered first: the move below runs until the button is released.
    result->Success();
    StartDrag();
  } else {
    result->NotImplemented();
  }
}

bool WindowMode::EnterMini(double width, double height,
                           std::optional<POINT> at) {
  if (mini_) return true;
  placement_.length = sizeof(WINDOWPLACEMENT);
  if (!GetWindowPlacement(window_, &placement_)) return false;
  // A maximised window would keep its maximised state under the new size:
  // Windows would then "restore" it to its full size as soon as it is
  // dragged. The placement above remembers that it was maximised.
  if (IsZoomed(window_)) ShowWindow(window_, SW_RESTORE);
  style_ = GetWindowLongPtr(window_, GWL_STYLE);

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

  SetWindowLongPtr(window_, GWL_STYLE,
                   (style_ & ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZEBOX |
                               WS_MAXIMIZE | WS_MINIMIZE)) |
                       WS_POPUP);
  SetCorners(window_, kCornersRoundSmall);
  SetWindowPos(window_, HWND_TOPMOST, position.x, position.y, w, h,
               SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  mini_ = true;
  return true;
}

std::optional<POINT> WindowMode::ExitMini() {
  if (!mini_) return std::nullopt;
  RECT rect;
  std::optional<POINT> at;
  if (GetWindowRect(window_, &rect)) at = POINT{rect.left, rect.top};

  SetWindowLongPtr(window_, GWL_STYLE, style_);
  SetCorners(window_, kCornersDefault);
  SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
  // Back where it was, maximised again if it was.
  if (placement_.showCmd == SW_SHOWMINIMIZED) {
    placement_.showCmd = SW_SHOWNORMAL;
  }
  SetWindowPlacement(window_, &placement_);
  mini_ = false;
  return at;
}

void WindowMode::StartDrag() {
  if (!mini_) return;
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
