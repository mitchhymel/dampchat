#ifndef RUNNER_HEADSET_MUTE_H_
#define RUNNER_HEADSET_MUTE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <map>
#include <memory>
#include <string>
#include <vector>

struct IMMDeviceEnumerator;
struct IAudioEndpointVolume;
class EndpointMuteCallback;
class DeviceChangeClient;

// Headset mute buttons during calls (lib/calls/platform/headset_mute.dart,
// channel dampchat/headset_mute).
//
// Windows reports a headset's mute button as the mute switch of its
// microphone endpoint: Bluetooth hands-free headsets send AT+VGM, USB
// headsets use their audio control. While a call is on this watches the
// mute of every capture endpoint and, for the ones the call records from
// (an audio session of this process), tells Dart when it flips. Muting in
// the app sets those endpoints' mute too, so the headset's light and next
// press agree with the call. When the call ends each endpoint is put back
// the way the call found it.
//
// Core Audio calls back on its own threads; everything is posted to the
// window and handled on the platform thread.
class HeadsetMute {
 public:
  HeadsetMute(flutter::BinaryMessenger* messenger, HWND window);
  ~HeadsetMute();

  // The window message the callbacks post; pass it to HandleMessage.
  static UINT Message();
  void HandleMessage(WPARAM wparam, LPARAM lparam);
  // Frees a message's data when there's no HeadsetMute to handle it.
  static void Discard(WPARAM wparam, LPARAM lparam);

 private:
  struct Endpoint {
    std::wstring id;
    IAudioEndpointVolume* volume = nullptr;
    EndpointMuteCallback* callback = nullptr;
  };

  void Start(bool muted);
  void SetMuted(bool muted);
  void Stop();
  void Rewatch();
  void Unwatch();
  bool IsCallEndpoint(const std::wstring& id);
  std::vector<Endpoint*> CallEndpoints();
  void Apply(Endpoint* endpoint, bool muted);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  IMMDeviceEnumerator* enumerator_ = nullptr;
  DeviceChangeClient* device_client_ = nullptr;
  std::vector<Endpoint> endpoints_;
  // Endpoint id -> its mute before the call first changed it.
  std::map<std::wstring, bool> original_;
  bool watching_ = false;
  bool app_muted_ = false;
};

#endif  // RUNNER_HEADSET_MUTE_H_
