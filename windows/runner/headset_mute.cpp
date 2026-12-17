#include "headset_mute.h"

#include <audiopolicy.h>
#include <endpointvolume.h>
#include <flutter/standard_method_codec.h>
#include <mmdeviceapi.h>

#include <algorithm>
#include <atomic>

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// Marks mute changes made by this app, so their notifications are ignored.
// {7c1f0b5e-3d1a-4c55-9a52-2f8e6f1d4a10}
const GUID kOwnChange = {0x7c1f0b5e,
                         0x3d1a,
                         0x4c55,
                         {0x9a, 0x52, 0x2f, 0x8e, 0x6f, 0x1d, 0x4a, 0x10}};

enum Kind : WPARAM { kMuteChanged = 1, kDevicesChanged = 2 };

struct MuteEvent {
  std::wstring id;
  bool muted;
};

template <typename T>
void SafeRelease(T*& p) {
  if (p) {
    p->Release();
    p = nullptr;
  }
}

std::wstring DeviceId(IMMDevice* device) {
  LPWSTR id = nullptr;
  std::wstring out;
  if (SUCCEEDED(device->GetId(&id)) && id) {
    out = id;
    ::CoTaskMemFree(id);
  }
  return out;
}

}  // namespace

// One capture endpoint's volume/mute notifications.
class EndpointMuteCallback : public IAudioEndpointVolumeCallback {
 public:
  EndpointMuteCallback(HWND window, std::wstring id)
      : window_(window), id_(std::move(id)) {}

  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG left = --refs_;
    if (left == 0) delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** out) override {
    if (riid == IID_IUnknown || riid == __uuidof(IAudioEndpointVolumeCallback)) {
      *out = static_cast<IAudioEndpointVolumeCallback*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }

  HRESULT STDMETHODCALLTYPE
  OnNotify(PAUDIO_VOLUME_NOTIFICATION_DATA data) override {
    if (!data || ::IsEqualGUID(data->guidEventContext, kOwnChange)) {
      return S_OK;
    }
    const bool muted = data->bMuted != FALSE;
    // Volume changes notify too; only pass on mute flips.
    if (last_.exchange(muted ? 1 : 0) == (muted ? 1 : 0)) return S_OK;
    auto* event = new MuteEvent{id_, muted};
    if (!::PostMessage(window_, HeadsetMute::Message(), kMuteChanged,
                       reinterpret_cast<LPARAM>(event))) {
      delete event;
    }
    return S_OK;
  }

  void SetLast(bool muted) { last_ = muted ? 1 : 0; }

 private:
  std::atomic<ULONG> refs_{1};
  std::atomic<int> last_{-1};
  HWND window_;
  std::wstring id_;
};

// Headsets connecting or disconnecting mid-call.
class DeviceChangeClient : public IMMNotificationClient {
 public:
  explicit DeviceChangeClient(HWND window) : window_(window) {}

  ULONG STDMETHODCALLTYPE AddRef() override { return ++refs_; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG left = --refs_;
    if (left == 0) delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid,
                                           void** out) override {
    if (riid == IID_IUnknown || riid == __uuidof(IMMNotificationClient)) {
      *out = static_cast<IMMNotificationClient*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }

  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override {
    return Changed();
  }
  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override {
    return Changed();
  }
  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override {
    return Changed();
  }
  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole,
                                                   LPCWSTR) override {
    return flow == eCapture ? Changed() : S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR,
                                                   const PROPERTYKEY) override {
    return S_OK;
  }

 private:
  HRESULT Changed() {
    ::PostMessage(window_, HeadsetMute::Message(), kDevicesChanged, 0);
    return S_OK;
  }

  std::atomic<ULONG> refs_{1};
  HWND window_;
};

UINT HeadsetMute::Message() {
  static const UINT message =
      ::RegisterWindowMessage(L"dampchat.HeadsetMute");
  return message;
}

HeadsetMute::HeadsetMute(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "dampchat/headset_mute",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
        bool muted = false;
        if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
          auto m = args->find(EncodableValue("muted"));
          if (m != args->end()) {
            if (const auto* v = std::get_if<bool>(&m->second)) muted = *v;
          }
        }
        if (call.method_name() == "start") {
          Start(muted);
        } else if (call.method_name() == "setMuted") {
          if (watching_) SetMuted(muted);
        } else if (call.method_name() == "stop") {
          Stop();
        } else {
          result->NotImplemented();
          return;
        }
        result->Success();
      });
}

HeadsetMute::~HeadsetMute() {
  Stop();
  if (channel_) channel_->SetMethodCallHandler(nullptr);
}

void HeadsetMute::Start(bool muted) {
  Stop();
  if (FAILED(::CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                                CLSCTX_ALL, IID_PPV_ARGS(&enumerator_)))) {
    enumerator_ = nullptr;
    return;
  }
  watching_ = true;
  device_client_ = new DeviceChangeClient(window_);
  enumerator_->RegisterEndpointNotificationCallback(device_client_);
  Rewatch();
  SetMuted(muted);
}

void HeadsetMute::Stop() {
  if (!watching_) return;
  watching_ = false;
  Unwatch();
  // Put back every endpoint the call muted or unmuted.
  for (const auto& [id, was_muted] : original_) {
    IMMDevice* device = nullptr;
    if (SUCCEEDED(enumerator_->GetDevice(id.c_str(), &device))) {
      IAudioEndpointVolume* volume = nullptr;
      if (SUCCEEDED(device->Activate(__uuidof(IAudioEndpointVolume),
                                     CLSCTX_ALL, nullptr,
                                     reinterpret_cast<void**>(&volume)))) {
        BOOL now = FALSE;
        if (SUCCEEDED(volume->GetMute(&now)) && (now != FALSE) != was_muted) {
          volume->SetMute(was_muted ? TRUE : FALSE, &kOwnChange);
        }
        SafeRelease(volume);
      }
      SafeRelease(device);
    }
  }
  original_.clear();
  if (device_client_) {
    enumerator_->UnregisterEndpointNotificationCallback(device_client_);
    SafeRelease(device_client_);
  }
  SafeRelease(enumerator_);
}

void HeadsetMute::Unwatch() {
  for (auto& e : endpoints_) {
    if (e.volume && e.callback) {
      e.volume->UnregisterControlChangeNotify(e.callback);
    }
    SafeRelease(e.callback);
    SafeRelease(e.volume);
  }
  endpoints_.clear();
}

void HeadsetMute::Rewatch() {
  Unwatch();
  if (!enumerator_) return;
  IMMDeviceCollection* devices = nullptr;
  if (FAILED(enumerator_->EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE,
                                             &devices))) {
    return;
  }
  UINT count = 0;
  devices->GetCount(&count);
  for (UINT i = 0; i < count; i++) {
    IMMDevice* device = nullptr;
    if (FAILED(devices->Item(i, &device))) continue;
    Endpoint e;
    e.id = DeviceId(device);
    if (SUCCEEDED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL,
                                   nullptr,
                                   reinterpret_cast<void**>(&e.volume)))) {
      e.callback = new EndpointMuteCallback(window_, e.id);
      BOOL muted = FALSE;
      if (SUCCEEDED(e.volume->GetMute(&muted))) {
        e.callback->SetLast(muted != FALSE);
      }
      e.volume->RegisterControlChangeNotify(e.callback);
      endpoints_.push_back(e);
    }
    SafeRelease(device);
  }
  SafeRelease(devices);
}

// Whether this process has an audio session on the endpoint: the call's
// microphone (WebRTC records in shared mode).
bool HeadsetMute::IsCallEndpoint(const std::wstring& id) {
  IMMDevice* device = nullptr;
  if (!enumerator_ || FAILED(enumerator_->GetDevice(id.c_str(), &device))) {
    return false;
  }
  bool found = false;
  IAudioSessionManager2* manager = nullptr;
  if (SUCCEEDED(device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL,
                                 nullptr,
                                 reinterpret_cast<void**>(&manager)))) {
    IAudioSessionEnumerator* sessions = nullptr;
    if (SUCCEEDED(manager->GetSessionEnumerator(&sessions))) {
      int count = 0;
      sessions->GetCount(&count);
      const DWORD self = ::GetCurrentProcessId();
      for (int i = 0; i < count && !found; i++) {
        IAudioSessionControl* control = nullptr;
        if (FAILED(sessions->GetSession(i, &control))) continue;
        IAudioSessionControl2* control2 = nullptr;
        if (SUCCEEDED(control->QueryInterface(IID_PPV_ARGS(&control2)))) {
          DWORD pid = 0;
          AudioSessionState state = AudioSessionStateExpired;
          control2->GetProcessId(&pid);
          control2->GetState(&state);
          found = pid == self && state != AudioSessionStateExpired;
          SafeRelease(control2);
        }
        SafeRelease(control);
      }
      SafeRelease(sessions);
    }
    SafeRelease(manager);
  }
  SafeRelease(device);
  return found;
}

// The endpoints the call records from, or the default microphones when
// that can't be told.
std::vector<HeadsetMute::Endpoint*> HeadsetMute::CallEndpoints() {
  std::vector<Endpoint*> out;
  for (auto& e : endpoints_) {
    if (IsCallEndpoint(e.id)) out.push_back(&e);
  }
  if (!out.empty() || !enumerator_) return out;
  for (ERole role : {eCommunications, eConsole}) {
    IMMDevice* device = nullptr;
    if (FAILED(enumerator_->GetDefaultAudioEndpoint(eCapture, role, &device))) {
      continue;
    }
    const std::wstring id = DeviceId(device);
    SafeRelease(device);
    for (auto& e : endpoints_) {
      if (e.id == id && std::find(out.begin(), out.end(), &e) == out.end()) {
        out.push_back(&e);
      }
    }
  }
  return out;
}

void HeadsetMute::Apply(Endpoint* endpoint, bool muted) {
  BOOL now = FALSE;
  if (FAILED(endpoint->volume->GetMute(&now))) return;
  if ((now != FALSE) == muted) return;
  original_.emplace(endpoint->id, now != FALSE);
  if (SUCCEEDED(endpoint->volume->SetMute(muted ? TRUE : FALSE,
                                          &kOwnChange))) {
    endpoint->callback->SetLast(muted);
  }
}

void HeadsetMute::SetMuted(bool muted) {
  app_muted_ = muted;
  for (Endpoint* e : CallEndpoints()) Apply(e, muted);
}

void HeadsetMute::HandleMessage(WPARAM wparam, LPARAM lparam) {
  if (wparam == kMuteChanged) {
    std::unique_ptr<MuteEvent> event(reinterpret_cast<MuteEvent*>(lparam));
    if (!watching_ || !event || event->muted == app_muted_) return;
    bool ours = false;
    for (Endpoint* e : CallEndpoints()) ours = ours || e->id == event->id;
    if (!ours) return;
    app_muted_ = event->muted;
    channel_->InvokeMethod(
        "muted", std::make_unique<EncodableValue>(EncodableMap{
                     {EncodableValue("muted"), EncodableValue(event->muted)},
                     {EncodableValue("source"),
                      EncodableValue("microphone mute switch")},
                 }));
  } else if (wparam == kDevicesChanged) {
    if (!watching_) return;
    Rewatch();
    // A headset that just connected starts out the way the call is.
    SetMuted(app_muted_);
  }
}

void HeadsetMute::Discard(WPARAM wparam, LPARAM lparam) {
  if (wparam == kMuteChanged) delete reinterpret_cast<MuteEvent*>(lparam);
}
