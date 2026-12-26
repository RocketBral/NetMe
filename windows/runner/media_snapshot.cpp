#include "media_snapshot.h"

#include <windows.h>

#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.Control.h>

namespace {

namespace control = winrt::Windows::Media::Control;

BOOL CALLBACK OnWindow(HWND hwnd, LPARAM param) {
  if (!::IsWindowVisible(hwnd)) return TRUE;
  wchar_t title[512];
  if (::GetWindowTextW(hwnd, title, 512) == 0) return TRUE;
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  HANDLE process = ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) return TRUE;
  wchar_t path[1024];
  DWORD size = 1024;
  if (::QueryFullProcessImageNameW(process, 0, path, &size)) {
    std::wstring exe(path, size);
    exe = exe.substr(exe.find_last_of(L'\\') + 1);
    reinterpret_cast<std::vector<WindowInfo>*>(param)->push_back(
        {winrt::to_string(exe), winrt::to_string(title)});
  }
  ::CloseHandle(process);
  return TRUE;
}

}  // namespace

std::vector<MediaSessionInfo> ReadMediaSessions() noexcept {
  std::vector<MediaSessionInfo> out;
  try {
    winrt::init_apartment();
  } catch (...) {
    return out;
  }
  try {
    auto manager =
        control::GlobalSystemMediaTransportControlsSessionManager::RequestAsync()
            .get();
    for (auto const& session : manager.GetSessions()) {
      try {
        MediaSessionInfo info;
        info.app = winrt::to_string(session.SourceAppUserModelId());
        info.playing =
            session.GetPlaybackInfo().PlaybackStatus() ==
            control::GlobalSystemMediaTransportControlsSessionPlaybackStatus::
                Playing;
        auto props = session.TryGetMediaPropertiesAsync().get();
        info.title = winrt::to_string(props.Title());
        info.artist = winrt::to_string(props.Artist());
        info.album = winrt::to_string(props.AlbumTitle());
        out.push_back(std::move(info));
      } catch (...) {
        // The session ended while it was being read.
      }
    }
  } catch (...) {
  }
  winrt::uninit_apartment();
  return out;
}

std::vector<WindowInfo> ReadWindows() {
  std::vector<WindowInfo> out;
  ::EnumWindows(OnWindow, reinterpret_cast<LPARAM>(&out));
  return out;
}
