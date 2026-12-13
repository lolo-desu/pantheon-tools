# gala-rounded-corners

Native **Gala 8.6.2 (Mutter 51)** GPU fragment shader plugin (`/usr/local/lib/gala/plugins/librounded-corners.so`) that enforces **uniform, anti-aliased 4-corner rounding** across all normal, dialog, and utility windows — eliminating asymmetric **"上圆下方"** (rounded top, sharp 90° square bottom) and mismatched corner radii across GTK3, GTK4, Electron, Chromium, Firefox, Qt, Steam, QQ, WeChat, Discord, and XWayland apps.

![gala-rounded-corners GPU verification preview](assets/gala-rounded-corners-preview.png)

## Why This Exists

On elementary OS 8 (`io.elementary.stylesheet.*`):
- Native GTK4 CSD windows use `border-radius: 0.5rem` (`~6–6.5px`) on all 4 corners.
- Native GTK3 windows (`window:not(.popup):not(.menu) > decoration`) and server-side decorated XWayland windows (`window.ssd` via `mutter-x11-frames`) use `border-radius: 6px 6px 0 0` — literally **rounded top, square bottom ("上圆下方")**.
- Third-party Electron, Qt, Firefox, Steam, QQ, and WeChat windows each draw completely different radii (`0px`, `6px`, `8px`, `10px`, `12px`, or square bottoms).

`gala-rounded-corners` attaches a lightweight Mutter 51 `Clutter.ShaderEffect` (`Cogl.SnippetHook.FRAGMENT`) to window actors directly in the compositor:
- **Radial live shadow remapping (zero bright triangular notch)**: Attaches directly to `Meta.WindowActor` for both Wayland CSD and XWayland (`MetaShadow`) windows, dynamically tracking live `Clutter.PaintVolume` margins. In all 4 corner quadrants, the shader samples the window's own real drop shadow from the two adjacent straight edges at exact radial distance `d` via `cogl_sampler0` with `C¹`-continuous `dir.y²` angular blending and composites the anti-aliased rounded corner over it with premultiplied Porter-Duff OVER — filling both CSD corner wedges and XWayland `MetaShadow` `opaque_region` cutouts seamlessly.
- **Premultiplied-RGBA exact**: Multiplies `cogl_color_out` directly after Cogl's built-in pipeline sampling (1 texture fetch, zero dark/bright premultiplied-alpha fringe).
- **Per-StageView fractional HiDPI AA**: Exact 1-physical-pixel Euclidean SDF anti-aliasing (`smoothstep(0.5, -0.5, d * scale)`) updated per `Clutter.StageView` (e.g., `1.0×` DP-1 + `1.25×` HDMI-2 simultaneously).
- **200Hz Gaming / Direct Scanout safe**: Completely **removes** (`remove_effect`) the shader effect whenever a window enters fullscreen, maximized, half-tiled, or minimized state so Mutter 51 Direct Scanout / unredirect works with zero overhead.
- **Live hot-reload config**: Edit `~/.config/gala-rounded-corners.conf` without restarting Gala (`GLib.FileMonitor`).

## Build & Install

```bash
meson setup build --prefix=/usr/local --libdir=lib --buildtype=release
ninja -C build
sudo ninja -C build install
```

Installs `/usr/local/lib/gala/plugins/librounded-corners.so` with `RUNPATH: [/usr/local/lib/gala:/usr/lib/mutter-51]`. Takes effect on next login / Gala session start.

## Configuration (Optional, Hot-Reloaded)

Works out of the box with zero configuration (`radius=8.0` logical px). To customize, create `~/.config/gala-rounded-corners.conf`:

```ini
# Enable or disable globally (default: true)
enabled=true

# Uniform corner radius in logical pixels (default: 8.0, range: 0–48)
radius=8

# Preserve client-side drop shadows outside frame_rect (default: true)
keep_csd_shadows=true

# Optional subtle 1px inner hairline border alpha (default: 0.0 = off)
border_alpha=0.0

# Extra comma-separated WM_CLASS / gtk_application_id exclusions
exclude=com.example.App,another-wm-class
```

Built-in exclusions: `gala`, `wingpanel`, `plank`, `io.elementary.dock`, `io.pantheon.snip`, `pantheon-snip`.

## License

GPL-3.0-or-later
