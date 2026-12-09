#ifndef RUNNER_CRASH_RECORDER_H_
#define RUNNER_CRASH_RECORDER_H_

// Notes native crashes (access violations, aborts, unhandled C++ exceptions
// in the engine or a plugin) in %LOCALAPPDATA%\dampchat\native_crash.txt so
// Settings > Diagnostics can show them after the next start. Records only the
// exception code, the module and offsets of the crashing call stack: no
// memory contents, nothing user-identifying. Nothing leaves the device.
void InstallCrashRecorder();

#endif  // RUNNER_CRASH_RECORDER_H_
