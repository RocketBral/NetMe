#ifndef RUNNER_PLAYER_BRIDGE_H_
#define RUNNER_PLAYER_BRIDGE_H_

#include <cstdint>
#include <functional>
#include <string>

// What the video player needs from Windows. Text is UTF-8.

// "videos", "downloads" or "pictures"; empty if the folder does not exist.
std::string KnownFolder(const std::string& name);

// While on, the screen neither turns off nor locks.
void KeepScreenOn(bool on);

// Runs |work| on the thumbnail thread, one at a time.
void RunInBackground(std::function<void()> work);

// Writes the Explorer thumbnail of |video| to |jpeg| and returns the length in
// milliseconds. Either may be missing: no file is written, or 0 is returned.
int64_t SaveThumbnail(const std::string& video, const std::string& jpeg);

#endif  // RUNNER_PLAYER_BRIDGE_H_
