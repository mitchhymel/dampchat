#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "crash_recorder.h"
#include "flutter_window.h"
#include "utils.h"

namespace {

// The COM class Windows starts when a notification is clicked; the same
// GUID as WindowsInitializationSettings.guid in
// lib/notifications/local_notifier.dart. flutter_local_notifications
// registers it while the app runs, which handles clicks then. Pointing it
// at this exe as well lets Windows start the app for a click on a
// notification left in Notification Center after the app was closed; the
// click is delivered once the app is up and has registered the class.
constexpr wchar_t kToastActivatorKey[] =
    L"Software\\Classes\\CLSID\\{9b9a8efd-09e4-4aa7-84a5-4cfe51801d67}"
    L"\\LocalServer32";

void RegisterToastActivator() {
  wchar_t path[MAX_PATH];
  const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return;
  const std::wstring command = L"\"" + std::wstring(path, length) + L"\"";
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kToastActivatorKey, nullptr, REG_SZ,
                    command.c_str(),
                    static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Notes native crashes for Settings > Diagnostics (read on next start).
  InstallCrashRecorder();

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Re-registered every start, so it follows the exe when it moves.
  RegisterToastActivator();

  // One copy per exe: launching it again (Start menu, a pinned icon) while
  // it runs, maybe hidden in the tray, shows the running window instead of
  // opening a second copy on the same database.
  const std::wstring mutex_name =
      L"Local\\dampchat-" + std::to_wstring(InstanceKey());
  HANDLE instance_mutex = ::CreateMutexW(nullptr, TRUE, mutex_name.c_str());
  if (instance_mutex && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    // We were just launched by the user, so we may hand over the right to
    // take the foreground.
    ::AllowSetForegroundWindow(ASFW_ANY);
    ::PostMessageW(HWND_BROADCAST, ShowWindowMessage(), InstanceKey(), 0);
    ::CloseHandle(instance_mutex);
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  // Reopen where the window was last time (first run: the size above).
  window.SetRememberPlacement(true);
  if (!window.Create(L"dampchat", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (instance_mutex) ::CloseHandle(instance_mutex);
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
