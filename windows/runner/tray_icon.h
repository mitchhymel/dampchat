#ifndef RUNNER_TRAY_ICON_H_
#define RUNNER_TRAY_ICON_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

// The dampchat icon in the notification area (system tray), shown while
// Settings > App info > "Close to system tray" is on. Clicks on it arrive at
// the window as |kCallbackMessage|. It carries the same unread/in-call badge
// as the taskbar button (scaled into its bottom-right corner), because a
// window hidden in the tray has no taskbar button to show it on.
class TrayIcon {
 public:
  // lparam's low word is the mouse message (WM_LBUTTONUP, WM_RBUTTONUP...).
  static constexpr UINT kCallbackMessage = WM_APP + 0x31;

  TrayIcon();
  ~TrayIcon();

  // Shows the icon (no-op if it's already there).
  void Add(HWND window);
  // Takes it away.
  void Remove();
  bool added() const { return added_; }

  // Same pixels and description as TaskbarBadge::Set. Empty |rgba| clears.
  void SetBadge(const std::vector<uint8_t>& rgba, int width, int height,
                const std::wstring& description);

  // Explorer sends this when it (re)starts; tray icons must be re-added.
  UINT taskbar_created_message() const { return taskbar_created_message_; }
  void Readd();

 private:
  HICON BuildIcon() const;
  void Notify(DWORD action);

  UINT taskbar_created_message_;
  HWND window_ = nullptr;
  bool added_ = false;
  HICON icon_ = nullptr;
  std::vector<uint8_t> badge_;
  int badge_width_ = 0;
  int badge_height_ = 0;
  std::wstring description_;
};

#endif  // RUNNER_TRAY_ICON_H_
