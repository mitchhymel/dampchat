#include "taskbar_badge.h"

namespace {

// An HICON from straight-alpha RGBA pixels.
HICON IconFromRgba(const std::vector<uint8_t>& rgba, int width, int height) {
  if (width <= 0 || height <= 0 ||
      rgba.size() < static_cast<size_t>(width) * height * 4) {
    return nullptr;
  }
  BITMAPV5HEADER header = {};
  header.bV5Size = sizeof(header);
  header.bV5Width = width;
  header.bV5Height = -height;  // Top-down rows.
  header.bV5Planes = 1;
  header.bV5BitCount = 32;
  header.bV5Compression = BI_BITFIELDS;
  header.bV5RedMask = 0x00FF0000;
  header.bV5GreenMask = 0x0000FF00;
  header.bV5BlueMask = 0x000000FF;
  header.bV5AlphaMask = 0xFF000000;

  HDC screen = ::GetDC(nullptr);
  void* bits = nullptr;
  HBITMAP color = ::CreateDIBSection(
      screen, reinterpret_cast<BITMAPINFO*>(&header), DIB_RGB_COLORS, &bits,
      nullptr, 0);
  ::ReleaseDC(nullptr, screen);
  if (!color || !bits) return nullptr;

  auto* out = static_cast<uint8_t*>(bits);
  const size_t pixels = static_cast<size_t>(width) * height;
  for (size_t i = 0; i < pixels; i++) {
    out[i * 4 + 0] = rgba[i * 4 + 2];  // B
    out[i * 4 + 1] = rgba[i * 4 + 1];  // G
    out[i * 4 + 2] = rgba[i * 4 + 0];  // R
    out[i * 4 + 3] = rgba[i * 4 + 3];  // A
  }
  // With a 32-bit colour bitmap the alpha channel wins; the mask only has
  // to exist.
  HBITMAP mask = ::CreateBitmap(width, height, 1, 1, nullptr);
  ICONINFO info = {};
  info.fIcon = TRUE;
  info.hbmColor = color;
  info.hbmMask = mask;
  HICON icon = ::CreateIconIndirect(&info);
  ::DeleteObject(color);
  ::DeleteObject(mask);
  return icon;
}

}  // namespace

TaskbarBadge::TaskbarBadge()
    : button_created_message_(
          ::RegisterWindowMessageW(L"TaskbarButtonCreated")) {}

TaskbarBadge::~TaskbarBadge() {
  if (icon_) ::DestroyIcon(icon_);
  if (taskbar_) taskbar_->Release();
}

void TaskbarBadge::Set(HWND window, const std::vector<uint8_t>& rgba,
                       int width, int height,
                       const std::wstring& description) {
  if (icon_) {
    ::DestroyIcon(icon_);
    icon_ = nullptr;
  }
  if (!rgba.empty()) icon_ = IconFromRgba(rgba, width, height);
  description_ = description;
  Apply(window);
}

void TaskbarBadge::Reapply(HWND window) {
  button_ready_ = true;
  // After an Explorer restart the old interface may be stale.
  if (taskbar_) {
    taskbar_->Release();
    taskbar_ = nullptr;
  }
  Apply(window);
}

void TaskbarBadge::Apply(HWND window) {
  // Until the button exists SetOverlayIcon fails; Reapply runs then. A
  // visible window has its button already, in case the message was missed.
  if (!window) return;
  if (!button_ready_ && !::IsWindowVisible(window)) return;
  if (!taskbar_) {
    ITaskbarList3* taskbar = nullptr;
    if (FAILED(::CoCreateInstance(CLSID_TaskbarList, nullptr,
                                  CLSCTX_INPROC_SERVER,
                                  IID_PPV_ARGS(&taskbar)))) {
      return;
    }
    if (FAILED(taskbar->HrInit())) {
      taskbar->Release();
      return;
    }
    taskbar_ = taskbar;
  }
  taskbar_->SetOverlayIcon(window, icon_,
                           icon_ ? description_.c_str() : nullptr);
}
