#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <cstdint>
#include <memory>

#include "headset_mute.h"
#include "taskbar_badge.h"
#include "tray_icon.h"
#include "win32_window.h"

// Posted to every top-level window by a second launch of the app (wparam =
// InstanceKey()), so the running copy shows its window, from the tray too.
UINT ShowWindowMessage();

// Identifies this exe by path, so a debug build and the installed app don't
// treat each other as the same app.
uint32_t InstanceKey();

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

  // dampchat/clipboard: reads images (GIFs first) from the clipboard and
  // copies images to it, which Flutter's own clipboard API can't.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      clipboard_channel_;

  // dampchat/app: closeWindow closes the window the normal way (so the
  // window placement is saved) before an update installs, and always quits,
  // even with close to tray on; setTaskbarBadge sets the overlay on the
  // taskbar button (unread, in a call) and the tray icon; setCloseToTray
  // turns the tray icon and hide-on-close on or off.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      app_channel_;

  TaskbarBadge taskbar_badge_;

  // dampchat/headset_mute: a headset's mute button mutes the call.
  std::unique_ptr<HeadsetMute> headset_mute_;

  // Shows the window again from the tray (or wherever it is).
  void ShowFromTray();
  // Really closes the window and exits, even with close to tray on.
  void Quit();
  void ShowTrayMenu();

  TrayIcon tray_icon_;
  // Settings > App info > Close to system tray: the close button hides the
  // window instead of quitting.
  bool close_to_tray_ = false;
  // Set once the app should truly exit (Quit in the tray menu, closeWindow
  // for an update, Windows signing out).
  bool quitting_ = false;
  // Before the window (and with it the engine and every plugin) goes, Dart
  // is asked to leave any call: tearing down flutter_webrtc with a call
  // still connected aborts inside libwebrtc. Set while waiting for Dart's
  // answer, and once it came (or the timeout below fired).
  bool asked_dart_to_quit_ = false;
  bool dart_ready_to_quit_ = false;
  // Closes anyway if Dart hasn't answered in time.
  static constexpr UINT_PTR kQuitTimeoutTimer = 0xD4C1;
  void AskDartToQuit(HWND hwnd);
  void FinishQuit(HWND hwnd);
  // Display on/off notifications, noted for crash reports.
  HPOWERNOTIFY display_notify_ = nullptr;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
