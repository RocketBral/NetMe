#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <thread>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Reports what is playing. Reading runs on |media_thread_| and the answer is
  // posted back, because channel replies must come from the platform thread.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> media_channel_;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> media_result_;
  std::thread media_thread_;

  // Files and thumbnails for the video player.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> player_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
