#include "player_bridge.h"

#include <windows.h>

#include <initguid.h>
#include <knownfolders.h>
#include <propkey.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wincodec.h>
#include <winrt/base.h>

#include <condition_variable>
#include <deque>
#include <filesystem>
#include <mutex>
#include <thread>

namespace {

// Lives until the process ends: a thumbnail may still be running at that point.
struct Queue {
  std::mutex mutex;
  std::condition_variable ready;
  std::deque<std::function<void()>> work;
};

void WriteJpeg(HBITMAP bitmap, const std::wstring& path) {
  auto factory = winrt::create_instance<IWICImagingFactory>(CLSID_WICImagingFactory);
  winrt::com_ptr<IWICBitmap> source;
  winrt::check_hresult(factory->CreateBitmapFromHBITMAP(
      bitmap, nullptr, WICBitmapIgnoreAlpha, source.put()));
  winrt::com_ptr<IWICFormatConverter> pixels;
  winrt::check_hresult(factory->CreateFormatConverter(pixels.put()));
  winrt::check_hresult(pixels->Initialize(source.get(), GUID_WICPixelFormat24bppBGR,
                                          WICBitmapDitherTypeNone, nullptr, 0,
                                          WICBitmapPaletteTypeCustom));
  winrt::com_ptr<IWICStream> stream;
  winrt::check_hresult(factory->CreateStream(stream.put()));
  winrt::check_hresult(stream->InitializeFromFilename(path.c_str(), GENERIC_WRITE));
  winrt::com_ptr<IWICBitmapEncoder> encoder;
  winrt::check_hresult(
      factory->CreateEncoder(GUID_ContainerFormatJpeg, nullptr, encoder.put()));
  winrt::check_hresult(encoder->Initialize(stream.get(), WICBitmapEncoderNoCache));
  winrt::com_ptr<IWICBitmapFrameEncode> frame;
  winrt::check_hresult(encoder->CreateNewFrame(frame.put(), nullptr));
  winrt::check_hresult(frame->Initialize(nullptr));
  winrt::check_hresult(frame->WriteSource(pixels.get(), nullptr));
  winrt::check_hresult(frame->Commit());
  winrt::check_hresult(encoder->Commit());
}

}  // namespace

std::string KnownFolder(const std::string& name) {
  const KNOWNFOLDERID& id = name == "videos"      ? FOLDERID_Videos
                            : name == "downloads" ? FOLDERID_Downloads
                                                  : FOLDERID_Pictures;
  PWSTR path = nullptr;
  std::string out;
  if (SUCCEEDED(::SHGetKnownFolderPath(id, 0, nullptr, &path))) {
    out = winrt::to_string(path);
  }
  ::CoTaskMemFree(path);
  return out;
}

void KeepScreenOn(bool on) {
  ::SetThreadExecutionState(
      on ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED : ES_CONTINUOUS);
}

void RunInBackground(std::function<void()> work) {
  static Queue* queue = [] {
    auto* q = new Queue();
    std::thread([q] {
      winrt::init_apartment(winrt::apartment_type::single_threaded);
      ::SetThreadPriority(::GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
      for (;;) {
        std::function<void()> next;
        {
          std::unique_lock lock(q->mutex);
          q->ready.wait(lock, [q] { return !q->work.empty(); });
          next = std::move(q->work.front());
          q->work.pop_front();
        }
        next();
      }
    }).detach();
    return q;
  }();
  {
    std::lock_guard lock(queue->mutex);
    queue->work.push_back(std::move(work));
  }
  queue->ready.notify_one();
}

int64_t SaveThumbnail(const std::string& video, const std::string& jpeg) try {
  const std::wstring from(winrt::to_hstring(video));
  // Reading a file that only exists in the cloud would download it.
  const DWORD attributes = ::GetFileAttributesW(from.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES ||
      (attributes & (FILE_ATTRIBUTE_OFFLINE | FILE_ATTRIBUTE_RECALL_ON_DATA_ACCESS))) {
    return 0;
  }
  winrt::com_ptr<IShellItem2> item;
  winrt::check_hresult(
      ::SHCreateItemFromParsingName(from.c_str(), nullptr, IID_PPV_ARGS(item.put())));
  ULONGLONG length = 0;  // in units of 100 ns
  if (FAILED(item->GetUInt64(PKEY_Media_Duration, &length))) length = 0;

  HBITMAP bitmap = nullptr;
  if (SUCCEEDED(item.as<IShellItemImageFactory>()->GetImage(
          SIZE{384, 384}, SIIGBF_THUMBNAILONLY | SIIGBF_BIGGERSIZEOK, &bitmap))) {
    const std::filesystem::path to(std::wstring(winrt::to_hstring(jpeg)));
    std::error_code ignored;
    std::filesystem::create_directories(to.parent_path(), ignored);
    const std::wstring part = to.wstring() + L".part";
    try {
      WriteJpeg(bitmap, part);
      ::MoveFileExW(part.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING);
    } catch (...) {
      ::DeleteFileW(part.c_str());
    }
    ::DeleteObject(bitmap);
  }
  return static_cast<int64_t>(length / 10000);
} catch (...) {
  return 0;
}
