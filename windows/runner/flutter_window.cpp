#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <algorithm>
#include <cwctype>
#include <fstream>
#include <iterator>
#include <optional>
#include <string>
#include <vector>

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

}  // namespace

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
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "hasImage") {
          result->Success(EncodableValue(ClipboardHasImage()));
        } else if (call.method_name() == "readImage") {
          result->Success(ReadClipboardImage());
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  clipboard_channel_ = nullptr;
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

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
