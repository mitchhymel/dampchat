#include "tray_icon.h"

#include <shellapi.h>

#include <algorithm>
#include <cmath>

#include "resource.h"
#include "taskbar_badge.h"

namespace {

constexpr UINT kTrayId = 1;

// The straight-alpha RGBA pixels of a |size| x |size| 32-bit icon, or false
// if it isn't one.
bool IconPixels(HICON icon, int size, std::vector<uint8_t>& rgba) {
  ICONINFO info = {};
  if (!::GetIconInfo(icon, &info)) return false;
  bool ok = false;
  BITMAP bitmap = {};
  if (info.hbmColor && ::GetObject(info.hbmColor, sizeof(bitmap), &bitmap) &&
      bitmap.bmWidth == size && bitmap.bmHeight == size) {
    BITMAPINFO bmi = {};
    bmi.bmiHeader.biSize = sizeof(bmi.bmiHeader);
    bmi.bmiHeader.biWidth = size;
    bmi.bmiHeader.biHeight = -size;  // Top-down rows.
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    std::vector<uint8_t> bgra(static_cast<size_t>(size) * size * 4);
    HDC screen = ::GetDC(nullptr);
    ok = ::GetDIBits(screen, info.hbmColor, 0, size, bgra.data(), &bmi,
                     DIB_RGB_COLORS) == size;
    ::ReleaseDC(nullptr, screen);
    if (ok) {
      bool has_alpha = false;
      rgba.resize(bgra.size());
      for (size_t i = 0; i < bgra.size(); i += 4) {
        rgba[i + 0] = bgra[i + 2];
        rgba[i + 1] = bgra[i + 1];
        rgba[i + 2] = bgra[i + 0];
        rgba[i + 3] = bgra[i + 3];
        has_alpha = has_alpha || bgra[i + 3] != 0;
      }
      // An icon without an alpha channel: treat it as opaque.
      if (!has_alpha) {
        for (size_t i = 3; i < rgba.size(); i += 4) rgba[i] = 255;
      }
    }
  }
  if (info.hbmColor) ::DeleteObject(info.hbmColor);
  if (info.hbmMask) ::DeleteObject(info.hbmMask);
  return ok;
}

// Draws |badge| (straight-alpha RGBA) shrunk into the bottom-right
// |box| x |box| corner of the |size| x |size| |rgba|, box-filtered.
void DrawBadge(std::vector<uint8_t>& rgba, int size,
               const std::vector<uint8_t>& badge, int badge_width,
               int badge_height, int box) {
  const int left = size - box;
  const int top = size - box;
  for (int y = 0; y < box; y++) {
    const int sy0 = y * badge_height / box;
    const int sy1 = std::max(sy0 + 1, (y + 1) * badge_height / box);
    for (int x = 0; x < box; x++) {
      const int sx0 = x * badge_width / box;
      const int sx1 = std::max(sx0 + 1, (x + 1) * badge_width / box);
      // Average in premultiplied alpha so edges don't go dark.
      double r = 0, g = 0, b = 0, a = 0;
      int count = 0;
      for (int sy = sy0; sy < sy1; sy++) {
        for (int sx = sx0; sx < sx1; sx++) {
          const uint8_t* p = &badge[(static_cast<size_t>(sy) * badge_width +
                                     sx) * 4];
          const double pa = p[3] / 255.0;
          r += p[0] * pa;
          g += p[1] * pa;
          b += p[2] * pa;
          a += pa;
          count++;
        }
      }
      if (count == 0 || a <= 0) continue;
      const double sa = a / count;
      const double sr = r / count, sg = g / count, sb = b / count;
      uint8_t* d = &rgba[(static_cast<size_t>(top + y) * size + left + x) * 4];
      const double da = d[3] / 255.0;
      const double out_a = sa + da * (1 - sa);
      if (out_a <= 0) continue;
      auto blend = [&](double src_premul, uint8_t dst) {
        const double v = (src_premul + dst * da * (1 - sa)) / out_a;
        return static_cast<uint8_t>(std::clamp(std::lround(v), 0L, 255L));
      };
      d[0] = blend(sr, d[0]);
      d[1] = blend(sg, d[1]);
      d[2] = blend(sb, d[2]);
      d[3] = static_cast<uint8_t>(std::lround(out_a * 255));
    }
  }
}

}  // namespace

TrayIcon::TrayIcon()
    : taskbar_created_message_(::RegisterWindowMessageW(L"TaskbarCreated")) {}

TrayIcon::~TrayIcon() {
  Remove();
  if (icon_) ::DestroyIcon(icon_);
}

void TrayIcon::Add(HWND window) {
  if (added_ || !window) return;
  window_ = window;
  if (!icon_) icon_ = BuildIcon();
  Notify(NIM_ADD);
  added_ = true;
}

void TrayIcon::Remove() {
  if (!added_) return;
  Notify(NIM_DELETE);
  added_ = false;
}

void TrayIcon::Readd() {
  if (!added_) return;
  Notify(NIM_ADD);
}

void TrayIcon::SetBadge(const std::vector<uint8_t>& rgba, int width,
                        int height, const std::wstring& description) {
  if (rgba.size() >= static_cast<size_t>(width) * height * 4 && width > 0 &&
      height > 0) {
    badge_ = rgba;
    badge_width_ = width;
    badge_height_ = height;
  } else {
    badge_.clear();
    badge_width_ = badge_height_ = 0;
  }
  description_ = badge_.empty() ? std::wstring() : description;
  if (icon_) ::DestroyIcon(icon_);
  icon_ = BuildIcon();
  if (added_) Notify(NIM_MODIFY);
}

HICON TrayIcon::BuildIcon() const {
  const int size = ::GetSystemMetrics(SM_CXSMICON);
  auto base = static_cast<HICON>(::LoadImageW(
      ::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
      size, size, LR_DEFAULTCOLOR));
  if (!base || badge_.empty()) return base;
  std::vector<uint8_t> rgba;
  if (!IconPixels(base, size, rgba)) return base;
  // About the share of the button the taskbar overlay covers.
  const int box = std::max(1, static_cast<int>(std::lround(size * 0.625)));
  DrawBadge(rgba, size, badge_, badge_width_, badge_height_, box);
  HICON icon = IconFromRgba(rgba, size, size);
  if (!icon) return base;
  ::DestroyIcon(base);
  return icon;
}

void TrayIcon::Notify(DWORD action) {
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = kTrayId;
  if (action != NIM_DELETE) {
    data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    data.uCallbackMessage = kCallbackMessage;
    data.hIcon = icon_;
    std::wstring tip = L"dampchat";
    if (!description_.empty()) tip += L"\n" + description_;
    wcsncpy_s(data.szTip, tip.c_str(), _TRUNCATE);
  }
  ::Shell_NotifyIconW(action, &data);
}
