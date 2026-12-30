#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "media_snapshot.h"
#include "player_bridge.h"

namespace {
constexpr UINT kMediaReady = WM_APP + 71;
constexpr UINT kThumbnailReady = WM_APP + 72;

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

EncodableValue* ReadSnapshot() {
  EncodableList sessions;
  for (const auto& s : ReadMediaSessions()) {
    sessions.push_back(EncodableValue(EncodableMap{
        {EncodableValue("app"), EncodableValue(s.app)},
        {EncodableValue("title"), EncodableValue(s.title)},
        {EncodableValue("artist"), EncodableValue(s.artist)},
        {EncodableValue("album"), EncodableValue(s.album)},
        {EncodableValue("playing"), EncodableValue(s.playing)},
    }));
  }
  EncodableList windows;
  for (const auto& w : ReadWindows()) {
    windows.push_back(EncodableValue(EncodableMap{
        {EncodableValue("process"), EncodableValue(w.process)},
        {EncodableValue("title"), EncodableValue(w.title)},
    }));
  }
  return new EncodableValue(EncodableMap{
      {EncodableValue("sessions"), EncodableValue(sessions)},
      {EncodableValue("windows"), EncodableValue(windows)},
  });
}

// A finished thumbnail, on its way back to the platform thread.
struct ThumbnailReply {
  std::unique_ptr<flutter::MethodResult<EncodableValue>> result;
  int64_t length = 0;
};

void HandlePlayer(HWND hwnd, const flutter::MethodCall<EncodableValue>& call,
                  std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const auto* text = std::get_if<std::string>(call.arguments());
  const auto* on = std::get_if<bool>(call.arguments());
  const auto* map = std::get_if<EncodableMap>(call.arguments());
  if (call.method_name() == "folder" && text) {
    result->Success(EncodableValue(KnownFolder(*text)));
  } else if (call.method_name() == "playing" && on) {
    KeepScreenOn(*on);
    result->Success();
  } else if (call.method_name() == "close") {
    KeepScreenOn(false);
    result->Success();
  } else if (call.method_name() == "preview" && map) {
    const auto from = std::get<std::string>(map->at(EncodableValue("from")));
    const auto to = std::get<std::string>(map->at(EncodableValue("to")));
    // std::function must be copyable, so the reply travels as a plain pointer.
    auto* reply = new ThumbnailReply{std::move(result)};
    RunInBackground([hwnd, from, to, reply] {
      reply->length = SaveThumbnail(from, to);
      if (!::PostMessage(hwnd, kThumbnailReady, 0, reinterpret_cast<LPARAM>(reply))) {
        delete reply;
      }
    });
  } else {
    result->NotImplemented();
  }
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  // Quitting from the tray leaves the window open. Clear the controller before it
  // goes away, or the messages sent meanwhile reach a dead engine.
  FlutterWindow::OnDestroy();
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  media_channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      flutter_controller_->engine()->messenger(), "netme/media",
      &flutter::StandardMethodCodec::GetInstance());
  media_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        if (call.method_name() != "snapshot") {
          result->NotImplemented();
          return;
        }
        if (media_result_) {  // The previous read is still running.
          result->Success();
          return;
        }
        media_result_ = std::move(result);
        if (media_thread_.joinable()) media_thread_.join();
        media_thread_ = std::thread([hwnd = GetHandle()]() {
          EncodableValue* value = ReadSnapshot();
          if (!::PostMessage(hwnd, kMediaReady, 0,
                             reinterpret_cast<LPARAM>(value))) {
            delete value;
          }
        });
      });

  player_channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      flutter_controller_->engine()->messenger(), "netme/player",
      &flutter::StandardMethodCodec::GetInstance());
  player_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        HandlePlayer(GetHandle(), call, std::move(result));
      });

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (media_thread_.joinable()) media_thread_.join();
  media_result_ = nullptr;
  media_channel_ = nullptr;
  player_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kMediaReady) {
    std::unique_ptr<EncodableValue> value(
        reinterpret_cast<EncodableValue*>(lparam));
    if (media_result_) {
      media_result_->Success(*value);
      media_result_ = nullptr;
    }
    return 0;
  }

  if (message == kThumbnailReady) {
    std::unique_ptr<ThumbnailReply> reply(reinterpret_cast<ThumbnailReply*>(lparam));
    if (player_channel_) reply->result->Success(EncodableValue(reply->length));
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
