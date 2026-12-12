#ifndef RUNNER_CRASH_RECORDER_H_
#define RUNNER_CRASH_RECORDER_H_

// Notes native crashes (access violations, aborts, unhandled C++ exceptions
// in the engine or a plugin) in %LOCALAPPDATA%\dampchat\native_crash.txt so
// Settings > Diagnostics can show them after the next start. Records only the
// exception code, the module and offsets of the crashing call stack: no
// memory contents, nothing user-identifying. Nothing leaves the device.
void InstallCrashRecorder();

// Remembers the latest sleep/wake or display on/off change, so a crash
// report can say how long before the crash it happened (graphics driver
// crashes often follow one). [event] must be a string literal.
void NoteCrashPowerEvent(const char* event);

#endif  // RUNNER_CRASH_RECORDER_H_
