> [!IMPORTANT]
> **Migrated to [pantheon-plus](https://github.com/lolo-desu/pantheon-plus):** All Pantheon 8 plugins (`gala-kimpanel`, `gala-rounded-corners`, `wingpanel-tray`), GTK4 utilities (`pantheon-clip`, `pantheon-snip`, `pantheon-pin`), and portal patches (`portal-no-flash`) are now consolidated and actively maintained in **[lolo-desu/pantheon-plus](https://github.com/lolo-desu/pantheon-plus)** with full **Arch Linux & Debian** support. The host-specific AMD iGPU Electron wrapper (`oopz-app`) has moved to **[lolo-desu/cachyos-host-config](https://github.com/lolo-desu/cachyos-host-config)**.
>
> **项目已整合迁移至 [pantheon-plus](https://github.com/lolo-desu/pantheon-plus)**：本仓库中的所有 Pantheon 8 插件、GTK4 桌面工具与 Portal 补丁现已统一整合至 **[lolo-desu/pantheon-plus](https://github.com/lolo-desu/pantheon-plus)**（支持 Arch 与 Debian）；宿主机 AMD 核显分流封装 `oopz-app` 已移至 **[lolo-desu/cachyos-host-config](https://github.com/lolo-desu/cachyos-host-config)**。本仓库代码保持原样供历史参考。

# pantheon-tools

Native GTK4 utilities crafted for **elementary OS Pantheon 8 (Wayland / Gala)** on Arch Linux / CachyOS.

专为 **Pantheon 8 Wayland (Gala)** 打造的原生桌面效率工具集，包含 Windows 11 风格 `Win+V` 剪贴板历史、Snipaste 风格多屏截图与贴图、Wingpanel 8 原生系统托盘插件（StatusNotifierItem / AppIndicator）、纯 Wayland Gala 合成器原生 Fcitx5 候选框插件（`gala-kimpanel`）、Gala 全窗口统一圆角 GPU 着色器插件（`gala-rounded-corners`），以及消除 Gala 截屏全屏白闪的 Portal 补丁。

![pantheon-clip light & dark preview](assets/pantheon-clip-preview.png)

---

## Included Tools / 包含组件

### 1. `pantheon-clip` — Win+V Floating Clipboard Manager / 浮动剪贴板管理器

- **Event-driven background daemon (`pantheon-clip-daemon`)**: Uses `XFixesSetSelectionOwnerNotify` through XWayland's native Mutter clipboard bridge — **0% idle CPU**, zero focus stealing, captures both text and images (PNG/JPEG/WebP/BMP/TIFF).
- **Privacy-aware**: Automatically skips password-manager hints (`x-kde-passwordManagerHint`, `application/x-keepass`, `x-gnome-password`).
- **Native GTK4 floating card (`pantheon-clip-ui`)**:
  - Follows elementary OS 8 light/dark stylesheet (`io.elementary.stylesheet.*`) automatically.
  - Single-instance `Super+V` toggle (press again to dismiss) + auto-dismiss on focus loss.
  - Instant search (just start typing or `Ctrl+F`), pin/unpin items, filter pinned-only, clear unpinned history, image thumbnails, and full keyboard navigation (`↑`/`↓`, `Enter`, `Delete`, `Esc`).
  - Atomic JSON storage in `~/.local/share/pantheon-clip/` (up to 100 entries).

### 2. `pantheon-snip` & `pantheon-pin` — Snipaste-Style Screenshot & Pin-to-Screen / 截图、标注与贴图

- **Multi-monitor HiDPI screenshot overlay (`pantheon-snip`)**:
  - Captures via `org.freedesktop.portal.Screenshot` with per-monitor HiDPI scaling and 11×11 pixel magnifier + live HEX/RGB color picker (press `C` before selecting to copy HEX).
  - **Inline vector & pixel annotations**: Rectangle (`1`), Ellipse (`2`), Arrow (`3`), Brush (`4`), Mosaic (`5`), Text (`6`), Undo (`Ctrl+Z`), stroke width & color palette.
  - **One-click actions**: Copy to clipboard (`Enter` / double-click / `Ctrl+C`), Save to `~/Pictures/Screenshots/` (`Ctrl+S`), Pin to screen (`T`), or hand off to **Satty** for advanced editing.
- **Frameless floating Pin-to-Screen window (`pantheon-pin`)**:
  - Launch directly from `pantheon-snip` (`T`) or standalone from clipboard/file (`pantheon-pin [image.png]`).
  - Drag anywhere to move, scroll wheel to zoom (`25%–400%`), `Ctrl + scroll` to adjust opacity (`25%–100%`), `1`/`0` to reset, `Ctrl+C` copy, `Ctrl+S` save, double-click or `Esc`/`Q` to close, right-click context menu.

### 3. `wingpanel-tray` — Native GTK4 System Tray Indicator for Wingpanel 8 / 顶栏系统托盘插件

- Native **GTK4 / `libwingpanel-9`** plugin (`/usr/lib/wingpanel-9/libtray.so`) providing **StatusNotifierItem (SNI) & Ayatana AppIndicator** support for background apps (**Steam, QQ, WeChat, Discord, Fcitx5, Sunshine**, etc.).
- Built-in `org.kde.StatusNotifierWatcher` D-Bus server with `NameOwnerChanged` cleanup, full `IconName` / `IconThemePath` / ARGB32 `IconPixmap` rendering at crisp HiDPI `16px`, and native `com.canonical.dbusmenu` popovers rendered inside Wingpanel's own `IndicatorPopover` with slide submenus, toggles, and icons.
- See [`wingpanel-tray/README.md`](wingpanel-tray/README.md) for build & install instructions.

### 4. `gala-kimpanel` — Pure-Wayland Gala 8.6.2 Native Fcitx5 Candidate Popup / 合成器原生输入法候选框插件

![gala-kimpanel light & dark preview](assets/gala-kimpanel-preview.png)

- Native **Gala 8.6.2 (Mutter 51)** compositor plugin (`/usr/local/lib/gala/plugins/libkimpanel.so`) implementing Fcitx5's `kimpanel` (`org.kde.impanel` / `org.kde.impanel2`) protocol directly inside `wm.ui_group` via `Clutter.Actor` + `Gala.Drawing.Canvas` + `PangoCairo`.
- **Native fractional HiDPI (`1.25×` / `2×`)** with physical-pixel quantum alignment — zero XWayland bilinear blur, pixel-exact `SetRelativeSpotRectV2` / `SetSpotRect` caret tracking with multi-monitor clamping & bottom-overflow flip-above-caret.
- **Faithful elementary OS 8 Blueberry concentric `R11 / 6px / R5` styling** with live Light/Dark auto-switching, clickable candidates / `<` `>` pager chevrons, wheel paging, and a built-in `StatusNotifierItem` + `dbusmenu` tray bridge so `wingpanel-tray` keeps the symbolic Fcitx5/Rime icon seamlessly.
- See [`gala-kimpanel/README.md`](gala-kimpanel/README.md) for build & install instructions.

### 5. `gala-rounded-corners` — Uniform Window Rounded Corners GPU Shader Plugin / 全窗口强制统一圆角着色器插件

![gala-rounded-corners GPU verification preview](assets/gala-rounded-corners-preview.png)

- Native **Gala 8.6.2 (Mutter 51)** GPU fragment shader plugin (`/usr/local/lib/gala/plugins/librounded-corners.so`) using `Clutter.ShaderEffect` (`Cogl.SnippetHook.FRAGMENT`) to enforce **identical anti-aliased 4-corner rounding** (`8.0` logical px default) across GTK3/GTK4, Electron, Firefox, Qt, Steam, QQ, WeChat, Discord, and XWayland apps — fixing "上圆下方" and mismatched window corners.
- **Radial live shadow remapping (zero bright triangular notch)**: Attaches directly to `Meta.WindowActor` (tracking live `Clutter.PaintVolume` margins for both Wayland CSD shadows and XWayland `MetaShadow`), sampling each window's own straight-edge drop shadow via `cogl_sampler0` with `C¹` `dir.y²` angular blending so rounded corners sit seamlessly over continuous curved shadows with zero premultiplied-alpha dark fringing and exact per-`StageView` fractional-HiDPI AA.
- **Direct Scanout safe**: Automatically detaches (`remove_effect`) for fullscreen games/video (200Hz unredirect intact), maximized, half-tiled, and minimized windows. Live hot-reload via `~/.config/gala-rounded-corners.conf`.
- See [`gala-rounded-corners/README.md`](gala-rounded-corners/README.md) for build & configuration details.

### 6. `portal-no-flash` — No-Flash Patch for `xdg-desktop-portal-pantheon` / 消除截屏全屏白闪

- Upstream `elementary/portals` hardcodes `flash = true` in `src/Screenshot/Portal.vala`, causing Gala to flash bright white across all monitors on every portal screenshot.
- [`portal-no-flash/build-no-flash-portal.sh`](portal-no-flash/build-no-flash-portal.sh) clones upstream, applies the clean 3-line `flash = false` patch, installs to `/usr/local/lib/xdg-desktop-portal-pantheon`, and configures a systemd user drop-in (`no-flash.conf`) without touching any pacman-owned files.
- See [`portal-no-flash/README.md`](portal-no-flash/README.md) for the exact diff and revert instructions.

---

## Dependencies / 依赖

### Arch Linux / CachyOS

```bash
sudo pacman -S --needed \
  python-gobject gtk4 python-cairo python-xlib python-pillow \
  wl-clipboard xclip libnotify

# Optional: advanced screenshot annotation handoff from pantheon-snip
sudo pacman -S --needed satty
```

> **Note:** On Wayland, `pantheon-clip-daemon` relies on XWayland's Mutter clipboard bridge (`python-xlib` + `xclip`), while `pantheon-clip-ui`, `pantheon-snip`, and `pantheon-pin` write natively to the Wayland clipboard via `wl-clipboard`.

---

## Installation / 安装

```bash
git clone https://github.com/lolo-desu/pantheon-tools.git
cd pantheon-tools
./install.sh
```

`install.sh` will:
1. Install `pantheon-clip-daemon`, `pantheon-clip-ui`, `pantheon-snip`, and `pantheon-pin` to `~/.local/bin/`.
2. Install and enable `~/.config/systemd/user/pantheon-clip.service`.
3. Install `no-flash.conf` automatically if `/usr/local/lib/xdg-desktop-portal-pantheon` is already built.

To also eliminate Gala's white screenshot flash:

```bash
./portal-no-flash/build-no-flash-portal.sh
```

---

## Recommended Shortcuts / 推荐快捷键

Open **System Settings → Keyboard → Custom** (**系统设置 → 键盘 → 自定义**) and bind:

| Shortcut / 快捷键 | Command / 命令 | Action / 功能 |
| :--- | :--- | :--- |
| `Super + V` | `~/.local/bin/pantheon-clip-ui` | Toggle floating clipboard history / 呼出或关闭剪贴板 |
| `Super + Shift + S` | `~/.local/bin/pantheon-snip` | Snipaste-style screenshot & annotate / 区域截图标注 |
| `Super + Shift + P` | `~/.local/bin/pantheon-pin` | *(Optional)* Pin clipboard image to screen / 直接贴图剪贴板图片 |

### In-App Shortcuts / 工具内快捷键

- **`pantheon-clip-ui`**: `↑`/`↓` select · `Enter` copy & close · `Delete` remove · `Ctrl+F` (or type directly) search · `Esc` close
- **`pantheon-snip`**: `C` pick pixel HEX (before selection) · `1`–`6` annotation tools · `Ctrl+Z` undo · `T` pin to screen · `Ctrl+S` save · `Enter` / double-click copy · `Esc` cancel
- **`pantheon-pin`**: Drag move · Scroll zoom · `Ctrl+Scroll` opacity · `1`/`0` reset · `Ctrl+C` copy · `Ctrl+S` save · Double-click / `Esc` / `Q` close · Right-click menu

---

## Repository Layout / 目录结构

```text
pantheon-tools/
├── assets/
│   ├── gala-kimpanel-preview.png
│   ├── gala-rounded-corners-preview.png
│   └── pantheon-clip-preview.png
├── gala-kimpanel/
│   ├── assets/
│   │   └── gala-kimpanel-preview.png
│   ├── meson.build
│   ├── README.md
│   ├── src/
│   │   ├── DBusService.vala
│   │   ├── Main.vala
│   │   ├── PopupActor.vala
│   │   ├── PreviewMain.vala
│   │   ├── Renderer.vala
│   │   ├── Theme.vala
│   │   └── TrayBridge.vala
│   └── vapi/
├── gala-rounded-corners/
│   ├── assets/
│   │   └── gala-rounded-corners-preview.png
│   ├── meson.build
│   ├── README.md
│   ├── src/
│   │   ├── Config.vala
│   │   ├── Main.vala
│   │   ├── ShaderEffect.vala
│   │   └── WindowTracker.vala
│   └── vapi/
├── pantheon-clip/
│   ├── pantheon-clip-daemon
│   ├── pantheon-clip-ui
│   └── pantheon-clip.service
├── pantheon-snip/
│   ├── pantheon-snip
│   └── pantheon-pin
├── portal-no-flash/
│   ├── README.md
│   ├── build-no-flash-portal.sh
│   └── no-flash.conf
├── wingpanel-tray/
│   ├── meson.build
│   ├── README.md
│   └── src/
│       ├── Indicator.vala
│       ├── Watcher.vala
│       ├── ItemIndicator.vala
│       └── DBusMenuView.vala
├── install.sh
├── LICENSE
└── README.md
```

## License

[MIT](LICENSE) © 2026 lolo-desu
