#include "crash_recorder.h"

#include <windows.h>

#include <csignal>
#include <cstdio>
#include <cstring>
#include <cwchar>

// Read back by lib/diagnostics/log_store_io.dart (parseNativeCrash):
// key=value lines, "---", then one "module+0xoffset" line per frame.
// Runs while the process is going down, so it only uses stack buffers and
// plain Win32 calls.

namespace {

wchar_t g_path[MAX_PATH * 2] = {};
LPTOP_LEVEL_EXCEPTION_FILTER g_previous = nullptr;
volatile LONG g_written = 0;

unsigned long long NowMs() {
  FILETIME ft;
  GetSystemTimeAsFileTime(&ft);
  ULARGE_INTEGER t;
  t.LowPart = ft.dwLowDateTime;
  t.HighPart = ft.dwHighDateTime;
  return (t.QuadPart - 116444736000000000ULL) / 10000ULL;
}

// "flutter_windows.dll+0x1a2b", or the bare address when no module has it
// (Dart code, JIT stubs). Only the file name: the folder has the user name.
bool DescribeAddress(DWORD64 address, char* out, size_t size) {
  HMODULE module = nullptr;
  if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                              GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCSTR>(address), &module) ||
      module == nullptr) {
    sprintf_s(out, size, "0x%llx", address);
    return false;
  }
  char path[MAX_PATH] = "?";
  GetModuleFileNameA(module, path, MAX_PATH);
  const char* name = path;
  for (const char* p = path; *p; ++p) {
    if (*p == '\\' || *p == '/') name = p + 1;
  }
  sprintf_s(out, size, "%s+0x%llx", name,
            address - reinterpret_cast<DWORD64>(module));
  return true;
}

void Append(HANDLE file, const char* text) {
  DWORD written = 0;
  WriteFile(file, text, static_cast<DWORD>(strlen(text)), &written, nullptr);
}

#if defined(_M_X64)
// Walks the stack with the unwind tables in each module. Stops at the first
// frame outside a module, since Dart code has no unwind info. Guarded: a
// broken stack mustn't fault the recorder itself.
void WriteStack(HANDLE file, const CONTEXT* start) {
  CONTEXT ctx = *start;
  char line[320];
  __try {
    for (int i = 0; i < 40 && ctx.Rip != 0; ++i) {
      const bool known = DescribeAddress(ctx.Rip, line, sizeof(line) - 2);
      strcat_s(line, "\n");
      Append(file, line);
      if (!known) break;
      DWORD64 image_base = 0;
      PRUNTIME_FUNCTION fn = RtlLookupFunctionEntry(ctx.Rip, &image_base, nullptr);
      if (fn == nullptr) {
        // Leaf function: the return address is on top of the stack.
        ctx.Rip = *reinterpret_cast<DWORD64*>(ctx.Rsp);
        ctx.Rsp += 8;
      } else {
        PVOID handler_data = nullptr;
        DWORD64 establisher = 0;
        RtlVirtualUnwind(UNW_FLAG_NHANDLER, image_base, ctx.Rip, fn, &ctx,
                         &handler_data, &establisher, nullptr);
      }
    }
  } __except (EXCEPTION_EXECUTE_HANDLER) {
  }
}
#endif

void Record(DWORD code, DWORD64 address, const CONTEXT* context) {
  if (InterlockedExchange(&g_written, 1) != 0 || g_path[0] == 0) return;
  HANDLE file = CreateFileW(g_path, GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                            FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  char line[400];
  sprintf_s(line, "kind=windows-native\ntime=%llu\n", NowMs());
  Append(file, line);
  if (code != 0) {
    sprintf_s(line, "code=0x%08lX\n", code);
  } else {
    sprintf_s(line, "code=ABORT\n");
  }
  Append(file, line);
  if (address != 0) {
    char where[320];
    DescribeAddress(address, where, sizeof(where));
    sprintf_s(line, "module=%s\n", where);
    Append(file, line);
  }
  Append(file, "---\n");
#if defined(_M_X64)
  if (context != nullptr) WriteStack(file, context);
#endif
  CloseHandle(file);
}

LONG WINAPI OnUnhandledException(EXCEPTION_POINTERS* info) {
  if (info != nullptr && info->ExceptionRecord != nullptr) {
    Record(info->ExceptionRecord->ExceptionCode,
           reinterpret_cast<DWORD64>(info->ExceptionRecord->ExceptionAddress),
           info->ContextRecord);
  }
  return g_previous != nullptr ? g_previous(info) : EXCEPTION_CONTINUE_SEARCH;
}

void OnAbort(int) {
  CONTEXT context = {};
  RtlCaptureContext(&context);
  Record(0, 0, &context);
  // Let the default behaviour (terminate) happen.
  signal(SIGABRT, SIG_DFL);
  raise(SIGABRT);
}

}  // namespace

void InstallCrashRecorder() {
  wchar_t base[MAX_PATH] = {};
  const DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) return;
  wcscpy_s(g_path, base);
  wcscat_s(g_path, L"\\dampchat");
  CreateDirectoryW(g_path, nullptr);
  wcscat_s(g_path, L"\\native_crash.txt");
  g_previous = SetUnhandledExceptionFilter(OnUnhandledException);
  signal(SIGABRT, OnAbort);
}
