#include "flutter_window.h"

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlobj.h>

#include <algorithm>
#include <cstring>
#include <cwctype>
#include <fstream>
#include <iterator>
#include <optional>
#include <string>
#include <vector>

#include "crash_recorder.h"
#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

// The bytes of clipboard format |format|. The clipboard must be open.
// GlobalSize can round up, but image decoders ignore trailing bytes.
std::vector<uint8_t> ReadClipboardBytes(UINT format) {
  std::vector<uint8_t> out;
  HANDLE handle = ::GetClipboardData(format);
  if (!handle) return out;
  const void* data = ::GlobalLock(handle);
  if (!data) return out;
  const SIZE_T size = ::GlobalSize(handle);
  const auto* bytes = static_cast<const uint8_t*>(data);
  out.assign(bytes, bytes + size);
  ::GlobalUnlock(handle);
  return out;
}

UINT GifFormat() { return ::RegisterClipboardFormatW(L"GIF"); }
UINT PngFormat() { return ::RegisterClipboardFormatW(L"PNG"); }
UINT HtmlFormat() { return ::RegisterClipboardFormatW(L"HTML Format"); }

bool IsImageFileName(const std::wstring& path) {
  const auto dot = path.find_last_of(L'.');
  if (dot == std::wstring::npos) return false;
  std::wstring ext = path.substr(dot + 1);
  std::transform(ext.begin(), ext.end(), ext.begin(),
                 [](wchar_t c) { return static_cast<wchar_t>(std::towlower(c)); });
  return ext == L"gif" || ext == L"png" || ext == L"jpg" || ext == L"jpeg" ||
         ext == L"webp" || ext == L"bmp";
}

// The first image file in a copied file list (Explorer's Copy). The
// clipboard must be open.
std::optional<std::wstring> CopiedImageFile() {
  if (!::IsClipboardFormatAvailable(CF_HDROP)) return std::nullopt;
  auto drop = static_cast<HDROP>(::GetClipboardData(CF_HDROP));
  if (!drop) return std::nullopt;
  const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  for (UINT i = 0; i < count; i++) {
    const UINT len = ::DragQueryFileW(drop, i, nullptr, 0);
    std::wstring path(len + 1, L'\0');
    ::DragQueryFileW(drop, i, path.data(), len + 1);
    path.resize(len);
    if (IsImageFileName(path)) return path;
  }
  return std::nullopt;
}

// The src of the first <img> in copied HTML (a GIF copied in a browser or
// from the emoji panel comes with one).
std::optional<std::string> CopiedImageUrl() {
  const UINT html_format = HtmlFormat();
  if (!::IsClipboardFormatAvailable(html_format)) return std::nullopt;
  const auto bytes = ReadClipboardBytes(html_format);
  const std::string html(bytes.begin(), bytes.end());
  const auto img = html.find("<img");
  if (img == std::string::npos) return std::nullopt;
  const auto src = html.find("src=", img);
  if (src == std::string::npos || src + 5 >= html.size()) return std::nullopt;
  const char quote = html[src + 4];
  if (quote != '"' && quote != '\'') return std::nullopt;
  const auto end = html.find(quote, src + 5);
  if (end == std::string::npos) return std::nullopt;
  std::string url = html.substr(src + 5, end - src - 5);
  if (url.rfind("http://", 0) != 0 && url.rfind("https://", 0) != 0) {
    return std::nullopt;
  }
  // HTML-escaped ampersands in query strings.
  for (size_t at; (at = url.find("&amp;")) != std::string::npos;) {
    url.replace(at, 5, "&");
  }
  return url;
}

// Every path in a copied file list (Explorer's Copy), for pasting files
// as attachments. Folders are filtered out in Dart.
EncodableValue ReadClipboardFiles() {
  flutter::EncodableList out;
  if (!::IsClipboardFormatAvailable(CF_HDROP)) return EncodableValue(out);
  if (!::OpenClipboard(nullptr)) return EncodableValue(out);
  auto drop = static_cast<HDROP>(::GetClipboardData(CF_HDROP));
  if (drop) {
    const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT i = 0; i < count; i++) {
      const UINT len = ::DragQueryFileW(drop, i, nullptr, 0);
      std::wstring path(len + 1, L'\0');
      ::DragQueryFileW(drop, i, path.data(), len + 1);
      path.resize(len);
      out.push_back(EncodableValue(Utf8FromUtf16(path.c_str())));
    }
  }
  ::CloseClipboard();
  return EncodableValue(out);
}

bool ClipboardHasImage() {
  return ::IsClipboardFormatAvailable(GifFormat()) ||
         ::IsClipboardFormatAvailable(PngFormat()) ||
         ::IsClipboardFormatAvailable(CF_DIB);
}

// Everything image-like on the clipboard; Dart picks which to use:
// {gif, png: bytes, file: bytes, fileName, url: <img src>, hasText}.
EncodableValue ReadClipboardImage() {
  if (!::OpenClipboard(nullptr)) return EncodableValue();
  EncodableMap out;
  const UINT gif = GifFormat();
  if (::IsClipboardFormatAvailable(gif)) {
    auto bytes = ReadClipboardBytes(gif);
    if (!bytes.empty()) out[EncodableValue("gif")] = EncodableValue(bytes);
  }
  if (auto path = CopiedImageFile()) {
    std::ifstream file(*path, std::ios::binary);
    std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)),
                               std::istreambuf_iterator<char>());
    if (!bytes.empty()) {
      const auto slash = path->find_last_of(L"\\/");
      const std::wstring name =
          slash == std::wstring::npos ? *path : path->substr(slash + 1);
      out[EncodableValue("file")] = EncodableValue(bytes);
      out[EncodableValue("fileName")] = EncodableValue(Utf8FromUtf16(name.c_str()));
    }
  }
  if (auto url = CopiedImageUrl()) {
    out[EncodableValue("url")] = EncodableValue(*url);
  }
  const UINT png = PngFormat();
  if (::IsClipboardFormatAvailable(png)) {
    auto bytes = ReadClipboardBytes(png);
    if (!bytes.empty()) out[EncodableValue("png")] = EncodableValue(bytes);
  }
  if (!out.empty()) {
    // Copying from Office or a web page also puts pictures on the
    // clipboard; Dart pastes text then unless asked for the image.
    out[EncodableValue("hasText")] =
        EncodableValue(::IsClipboardFormatAvailable(CF_UNICODETEXT) != 0);
  }
  ::CloseClipboard();
  if (out.empty()) return EncodableValue();
  return EncodableValue(out);
}

// Puts |bytes| on the open clipboard as |format|. Returns whether it took.
bool SetClipboardBytes(UINT format, const std::vector<uint8_t>& bytes) {
  if (bytes.empty()) return false;
  HGLOBAL handle = ::GlobalAlloc(GMEM_MOVEABLE, bytes.size());
  if (!handle) return false;
  void* data = ::GlobalLock(handle);
  if (!data) {
    ::GlobalFree(handle);
    return false;
  }
  memcpy(data, bytes.data(), bytes.size());
  ::GlobalUnlock(handle);
  if (!::SetClipboardData(format, handle)) {
    ::GlobalFree(handle);
    return false;
  }
  return true;
}

// A CF_HDROP file list holding just |path|, so pasting into Explorer, or
// apps like Discord, gets the file itself (animated, for GIFs).
std::vector<uint8_t> FileDrop(const std::wstring& path) {
  std::vector<uint8_t> out(sizeof(DROPFILES) +
                           (path.size() + 2) * sizeof(wchar_t));
  auto* drop = reinterpret_cast<DROPFILES*>(out.data());
  drop->pFiles = sizeof(DROPFILES);
  drop->fWide = TRUE;
  memcpy(out.data() + sizeof(DROPFILES), path.c_str(),
         path.size() * sizeof(wchar_t));
  return out;  // Zero-filled, so the list ends with two NULs.
}

const std::vector<uint8_t>* BytesArg(const EncodableMap& args,
                                     const char* key) {
  auto it = args.find(EncodableValue(key));
  if (it == args.end()) return nullptr;
  return std::get_if<std::vector<uint8_t>>(&it->second);
}

// Replaces the clipboard with an image: |args| holds "png" and "dib"
// (CF_DIB) bytes and, for GIFs, "gif" bytes and the "path" of a copy on
// disk. Returns false (the system shows no confirmation of its own).
bool WriteClipboardImage(const EncodableMap& args, HWND owner) {
  // Another app may hold the clipboard for a moment.
  bool open = false;
  for (int i = 0; i < 5 && !open; i++) {
    open = ::OpenClipboard(owner) != 0;
    if (!open) ::Sleep(20);
  }
  if (!open) return false;
  ::EmptyClipboard();
  bool ok = false;
  if (auto png = BytesArg(args, "png")) ok = SetClipboardBytes(PngFormat(), *png) || ok;
  if (auto dib = BytesArg(args, "dib")) ok = SetClipboardBytes(CF_DIB, *dib) || ok;
  if (auto gif = BytesArg(args, "gif")) ok = SetClipboardBytes(GifFormat(), *gif) || ok;
  auto path = args.find(EncodableValue("path"));
  if (path != args.end()) {
    if (auto utf8 = std::get_if<std::string>(&path->second)) {
      const int len = ::MultiByteToWideChar(CP_UTF8, 0, utf8->c_str(), -1,
                                            nullptr, 0);
      if (len > 0) {
        std::wstring wide(len, L'\0');
        ::MultiByteToWideChar(CP_UTF8, 0, utf8->c_str(), -1, wide.data(), len);
        wide.resize(len - 1);
        ok = SetClipboardBytes(CF_HDROP, FileDrop(wide)) || ok;
      }
    }
  }
  ::CloseClipboard();
  return ok;
}

std::wstring Utf16FromUtf8(const std::string& utf8) {
  const int len =
      ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring wide(len, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, wide.data(), len);
  wide.resize(len - 1);
  return wide;
}

int IntArg(const EncodableMap& args, const char* key) {
  auto it = args.find(EncodableValue(key));
  if (it == args.end()) return 0;
  if (const auto* v = std::get_if<int32_t>(&it->second)) return *v;
  if (const auto* v = std::get_if<int64_t>(&it->second)) {
    return static_cast<int>(*v);
  }
  return 0;
}

// Shows [hwnd] (restoring it if minimized) and makes it the foreground
// window. Used when a notification is clicked: Windows lets the app that
// was activated by a toast take the foreground, so SetForegroundWindow
// normally works; if it is refused anyway, the taskbar button flashes.
void BringWindowToFront(HWND hwnd) {
  if (!hwnd) return;
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  } else if (!::IsWindowVisible(hwnd)) {
    ::ShowWindow(hwnd, SW_SHOW);
  }
  if (::SetForegroundWindow(hwnd)) return;
  // Joining the foreground window's input queue lets us take focus from it.
  const HWND foreground = ::GetForegroundWindow();
  const DWORD foreground_thread =
      foreground ? ::GetWindowThreadProcessId(foreground, nullptr) : 0;
  const DWORD this_thread = ::GetCurrentThreadId();
  if (foreground_thread && foreground_thread != this_thread &&
      ::AttachThreadInput(this_thread, foreground_thread, TRUE)) {
    ::BringWindowToTop(hwnd);
    const bool ok = ::SetForegroundWindow(hwnd) != 0;
    ::AttachThreadInput(this_thread, foreground_thread, FALSE);
    if (ok) return;
  }
  FLASHWINFO flash{sizeof(FLASHWINFO), hwnd, FLASHW_ALL | FLASHW_TIMERNOFG, 0,
                   0};
  ::FlashWindowEx(&flash);
}

}  // namespace

UINT ShowWindowMessage() {
  static const UINT message =
      ::RegisterWindowMessageW(L"dampchat-show-window");
  return message;
}

uint32_t InstanceKey() {
  static const uint32_t key = [] {
    wchar_t path[MAX_PATH];
    const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
    std::wstring exe(path, length);
    std::transform(exe.begin(), exe.end(), exe.begin(), [](wchar_t c) {
      return static_cast<wchar_t>(std::towlower(c));
    });
    // FNV-1a, so every copy of the exe at this path agrees.
    uint32_t hash = 2166136261u;
    for (wchar_t c : exe) {
      hash ^= static_cast<uint32_t>(c);
      hash *= 16777619u;
    }
    return hash;
  }();
  return key;
}

void FlutterWindow::ShowFromTray() {
  BringWindowToFront(GetHandle());
  if (flutter_controller_) flutter_controller_->ForceRedraw();
}

void FlutterWindow::Quit() {
  quitting_ = true;
  ::PostMessage(GetHandle(), WM_CLOSE, 0, 0);
}

void FlutterWindow::AskDartToQuit(HWND hwnd) {
  if (asked_dart_to_quit_) return;  // Already waiting.
  asked_dart_to_quit_ = true;
  if (!app_channel_) {
    FinishQuit(hwnd);
    return;
  }
  // Leaving a call means a few requests to the homeserver and LiveKit, so
  // give it a moment, but never leave the user with a window that won't
  // close.
  ::SetTimer(hwnd, kQuitTimeoutTimer, 5000, nullptr);
  auto done = [this, hwnd]() { FinishQuit(hwnd); };
  app_channel_->InvokeMethod(
      "prepareToQuit", nullptr,
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [done](const flutter::EncodableValue*) { done(); },
          [done](const std::string&, const std::string&,
                 const flutter::EncodableValue*) { done(); },
          [done]() { done(); }));
}

void FlutterWindow::FinishQuit(HWND hwnd) {
  if (dart_ready_to_quit_) return;
  dart_ready_to_quit_ = true;
  quitting_ = true;
  ::KillTimer(hwnd, kQuitTimeoutTimer);
  // Posted, so the method reply (or timer) finishes before the window goes.
  ::PostMessage(hwnd, WM_CLOSE, 0, 0);
}

void FlutterWindow::ShowTrayMenu() {
  constexpr UINT kOpen = 1;
  constexpr UINT kQuit = 2;
  HWND hwnd = GetHandle();
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenuW(menu, MF_STRING, kOpen, L"Open dampchat");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kQuit, L"Quit dampchat");
  ::SetMenuDefaultItem(menu, kOpen, FALSE);
  POINT point;
  ::GetCursorPos(&point);
  // Without this the menu doesn't close when you click elsewhere.
  ::SetForegroundWindow(hwnd);
  const UINT command = static_cast<UINT>(::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, point.x, point.y,
      0, hwnd, nullptr));
  ::PostMessage(hwnd, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  if (command == kOpen) {
    ShowFromTray();
  } else if (command == kQuit) {
    Quit();
  }
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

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
  clipboard_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "dampchat/clipboard",
          &flutter::StandardMethodCodec::GetInstance());
  clipboard_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "hasImage") {
          result->Success(EncodableValue(ClipboardHasImage()));
        } else if (call.method_name() == "readImage") {
          result->Success(ReadClipboardImage());
        } else if (call.method_name() == "writeImage") {
          const auto* args = std::get_if<EncodableMap>(call.arguments());
          if (!args || !WriteClipboardImage(*args, GetHandle())) {
            result->Error("copy_failed", "Couldn't write to the clipboard");
            return;
          }
          result->Success(EncodableValue(false));
        } else if (call.method_name() == "hasFiles") {
          result->Success(
              EncodableValue(::IsClipboardFormatAvailable(CF_HDROP) != 0));
        } else if (call.method_name() == "readFiles") {
          result->Success(ReadClipboardFiles());
        } else {
          result->NotImplemented();
        }
      });
  app_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "dampchat/app",
          &flutter::StandardMethodCodec::GetInstance());
  app_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "closeWindow") {
          // Posted (by Quit), so the reply reaches Dart before the window
          // goes.
          Quit();
          result->Success();
        } else if (call.method_name() == "setCloseToTray") {
          const auto* args = std::get_if<EncodableMap>(call.arguments());
          bool enabled = false;
          if (args) {
            auto e = args->find(EncodableValue("enabled"));
            if (e != args->end()) {
              if (const auto* v = std::get_if<bool>(&e->second)) enabled = *v;
            }
          }
          close_to_tray_ = enabled;
          if (enabled) {
            tray_icon_.Add(GetHandle());
          } else {
            tray_icon_.Remove();
            // Nothing could bring a hidden window back without the icon.
            if (!::IsWindowVisible(GetHandle())) ShowFromTray();
          }
          result->Success();
        } else if (call.method_name() == "setTaskbarBadge") {
          // {rgba, width, height, description}, or null to clear.
          const auto* args = std::get_if<EncodableMap>(call.arguments());
          std::vector<uint8_t> rgba;
          int width = 0, height = 0;
          std::wstring description;
          if (args) {
            if (const auto* bytes = BytesArg(*args, "rgba")) rgba = *bytes;
            width = IntArg(*args, "width");
            height = IntArg(*args, "height");
            auto d = args->find(EncodableValue("description"));
            if (d != args->end()) {
              if (const auto* text = std::get_if<std::string>(&d->second)) {
                description = Utf16FromUtf8(*text);
              }
            }
          }
          taskbar_badge_.Set(GetHandle(), rgba, width, height, description);
          tray_icon_.SetBadge(rgba, width, height, description);
          result->Success();
        } else if (call.method_name() == "focusWindow") {
          BringWindowToFront(GetHandle());
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
  headset_mute_ = std::make_unique<HeadsetMute>(
      flutter_controller_->engine()->messenger(), GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  // Monitor on/off/dimmed arrives as WM_POWERBROADCAST, noted for crash
  // reports. GUID_CONSOLE_DISPLAY_STATE, spelled out so no extra lib.
  static const GUID kConsoleDisplayState = {
      0x6fe69556, 0x704a, 0x47a0,
      {0x8f, 0x24, 0xc2, 0x8d, 0x93, 0x6f, 0xda, 0x47}};
  display_notify_ = ::RegisterPowerSettingNotification(
      GetHandle(), &kConsoleDisplayState, DEVICE_NOTIFY_WINDOW_HANDLE);

  return true;
}

void FlutterWindow::OnDestroy() {
  if (display_notify_) {
    ::UnregisterPowerSettingNotification(display_notify_);
    display_notify_ = nullptr;
  }
  tray_icon_.Remove();
  clipboard_channel_ = nullptr;
  app_channel_ = nullptr;
  headset_mute_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == taskbar_badge_.button_created_message()) {
    taskbar_badge_.Reapply(hwnd);
    return 0;
  }
  if (message == tray_icon_.taskbar_created_message()) {
    tray_icon_.Readd();
    return 0;
  }
  if (message == HeadsetMute::Message()) {
    if (headset_mute_) {
      headset_mute_->HandleMessage(wparam, lparam);
    } else if (wparam != 0 && lparam != 0) {
      // A mute event posted as the window was closing.
      HeadsetMute::Discard(wparam, lparam);
    }
    return 0;
  }
  if (message == ShowWindowMessage()) {
    // Another launch of this same exe: show this window instead.
    if (static_cast<uint32_t>(wparam) == InstanceKey()) ShowFromTray();
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_CLOSE:
      if (close_to_tray_ && !quitting_) {
        // Hide instead of quitting. Saved now: SavePlacement skips hidden
        // windows, so the real quit later won't.
        SavePlacement(hwnd);
        ::ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      if (!dart_ready_to_quit_) {
        // Really quitting: let Dart hang up first (see AskDartToQuit).
        AskDartToQuit(hwnd);
        return 0;
      }
      break;
    case WM_TIMER:
      if (wparam == kQuitTimeoutTimer) {
        FinishQuit(hwnd);
        return 0;
      }
      break;
    case WM_POWERBROADCAST:
      // Graphics driver crashes often follow sleep or the screen going off,
      // so a crash report says how long ago the last one was.
      if (wparam == PBT_APMSUSPEND) {
        NoteCrashPowerEvent("sleep");
      } else if (wparam == PBT_APMRESUMEAUTOMATIC) {
        NoteCrashPowerEvent("wake");
      } else if (wparam == PBT_POWERSETTINGCHANGE && lparam != 0) {
        const auto* setting =
            reinterpret_cast<const POWERBROADCAST_SETTING*>(lparam);
        if (setting->DataLength >= sizeof(DWORD)) {
          const DWORD state = *reinterpret_cast<const DWORD*>(setting->Data);
          NoteCrashPowerEvent(state == 0   ? "display off"
                              : state == 2 ? "display dimmed"
                                           : "display on");
        }
      }
      break;
    case WM_DISPLAYCHANGE:
      NoteCrashPowerEvent("display mode changed");
      break;
    case WM_ENDSESSION:
      // Signing out or shutting down (or an installer's Restart Manager):
      // the process ends without WM_CLOSE.
      if (wparam) {
        quitting_ = true;
        tray_icon_.Remove();
      }
      break;
    case TrayIcon::kCallbackMessage:
      switch (LOWORD(lparam)) {
        case WM_LBUTTONUP:
        case WM_LBUTTONDBLCLK:
          ShowFromTray();
          break;
        case WM_RBUTTONUP:
        case WM_CONTEXTMENU:
          ShowTrayMenu();
          break;
      }
      return 0;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
