#ifndef RUNNER_TASKBAR_BADGE_H_
#define RUNNER_TASKBAR_BADGE_H_

#include <shobjidl.h>
#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

// An HICON from |width| x |height| straight-alpha RGBA pixels (rows top to
// bottom), or null. Also used for the tray icon.
HICON IconFromRgba(const std::vector<uint8_t>& rgba, int width, int height);

// The small overlay icon Windows draws over the bottom-right corner of the
// app's taskbar button (ITaskbarList3::SetOverlayIcon). Dart draws the
// picture (unread dot or count, in-call icon) and hands over its pixels.
class TaskbarBadge {
 public:
  TaskbarBadge();
  ~TaskbarBadge();

  // |rgba| is |width| x |height| straight-alpha RGBA, rows top to bottom.
  // |description| is read out by screen readers. Empty |rgba| clears it.
  void Set(HWND window, const std::vector<uint8_t>& rgba, int width,
           int height, const std::wstring& description);

  // The message Explorer sends once the taskbar button exists (and again
  // after Explorer restarts); overlays set before then are lost.
  UINT button_created_message() const { return button_created_message_; }

  // Re-applies the current overlay, for |button_created_message|.
  void Reapply(HWND window);

 private:
  void Apply(HWND window);

  UINT button_created_message_;
  ITaskbarList3* taskbar_ = nullptr;
  bool button_ready_ = false;
  HICON icon_ = nullptr;
  std::wstring description_;
};

#endif  // RUNNER_TASKBAR_BADGE_H_
