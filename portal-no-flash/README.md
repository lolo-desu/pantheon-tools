# Portal No-Flash Patch (`xdg-desktop-portal-pantheon`)

消除 Pantheon 8 / Gala 截屏时的全屏刺眼白闪 / Eliminates Gala's blinding full-screen white screenshot flash.

## Why / 原因

In upstream [`elementary/portals`](https://github.com/elementary/portals), `src/Screenshot/Portal.vala` hardcodes `flash = true` on all three `org.gnome.Shell.Screenshot` DBus calls to Gala. Whenever any portal-based screenshot tool (including `pantheon-snip`) captures the screen, Gala plays a full-screen white flash animation.

上游 `elementary/portals` 在 `src/Screenshot/Portal.vala` 中对 Gala 的三个截屏 DBus 调用硬编码了 `flash = true`，导致每次通过 Portal 截屏都会触发全屏白闪。

## Exact 3-Line Patch / 精确 3 行补丁

In `src/Screenshot/Portal.vala`:

```diff
--- a/src/Screenshot/Portal.vala
+++ b/src/Screenshot/Portal.vala
@@ -81,7 +81,7 @@ public class Screenshot.Portal : Object {
                 if (redact) {
                     yield conceal_text ();
                 }
-                yield screenshot_proxy.screenshot (grab_pointer, true, tmp_filename, out success, out filename_used);
+                yield screenshot_proxy.screenshot (grab_pointer, false, tmp_filename, out success, out filename_used);

                 if (!success) {
                     throw new GLib.IOError.FAILED ("Failed to take screenshot");
@@ -95,7 +95,7 @@ public class Screenshot.Portal : Object {
                 if (redact) {
                     yield conceal_text ();
                 }
-                yield screenshot_proxy.screenshot_window (true, grab_pointer, true, tmp_filename, out success, out filename_used);
+                yield screenshot_proxy.screenshot_window (true, grab_pointer, false, tmp_filename, out success, out filename_used);

                 if (!success) {
                     throw new GLib.IOError.FAILED ("Failed to take screenshot");
@@ -112,7 +112,7 @@ public class Screenshot.Portal : Object {
                 if (redact) {
                     yield conceal_text ();
                 }
-                yield screenshot_proxy.screenshot_area_with_cursor (x, y, width, height, grab_pointer, true, tmp_filename, out success, out filename_used);
+                yield screenshot_proxy.screenshot_area_with_cursor (x, y, width, height, grab_pointer, false, tmp_filename, out success, out filename_used);

                 if (!success) {
                     throw new GLib.IOError.FAILED ("Failed to take screenshot");
```

## Build & Install / 编译安装

This installs the patched binary to `/usr/local/lib/xdg-desktop-portal-pantheon` and activates it via a user-level systemd drop-in (`~/.config/systemd/user/xdg-desktop-portal-pantheon.service.d/no-flash.conf`), keeping `/usr/lib/xdg-desktop-portal-pantheon` (pacman-owned) completely untouched and upgrade-safe.

### Build Dependencies (Arch / CachyOS)

```bash
sudo pacman -S --needed git meson ninja vala base-devel \
  accountsservice granite7 gtk4 libadwaita libgee libx11 pantheon-wayland
```

### Run the Automated Script

```bash
./build-no-flash-portal.sh
```

To pin a specific upstream tag/branch (optional):

```bash
PORTALS_REF=8.2.0 ./build-no-flash-portal.sh
```

### Revert / 还原

```bash
rm -f ~/.config/systemd/user/xdg-desktop-portal-pantheon.service.d/no-flash.conf
sudo rm -f /usr/local/lib/xdg-desktop-portal-pantheon
systemctl --user daemon-reload
systemctl --user restart xdg-desktop-portal-pantheon.service
```
