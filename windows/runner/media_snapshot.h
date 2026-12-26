#ifndef RUNNER_MEDIA_SNAPSHOT_H_
#define RUNNER_MEDIA_SNAPSHOT_H_

#include <string>
#include <vector>

struct MediaSessionInfo {
  std::string app;
  std::string title;
  std::string artist;
  std::string album;
  bool playing = false;
};

struct WindowInfo {
  std::string process;
  std::string title;
};

// Blocks while Windows answers, so call it off the UI thread.
std::vector<MediaSessionInfo> ReadMediaSessions() noexcept;
std::vector<WindowInfo> ReadWindows();

#endif  // RUNNER_MEDIA_SNAPSHOT_H_
