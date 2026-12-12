# wingpanel-datetime-zh

Natural Simplified Chinese date/time formatting and balanced spacing for the **elementary OS Pantheon 8 (`wingpanel-9`)** top-bar clock (`libdatetime.so`).

为 **Pantheon 8 Wingpanel** 顶栏居中时间日期插件（`wingpanel-indicator-datetime`）提供自然简体中文排版、时段词和舒适间距。

---

## Before vs. After / 修改前后对比

| State | Rendered Top Bar |
| --- | --- |
| **Before** (stock `granite-7` + `12px` gap) | `日, 12月 13    04:19` |
| **After** (12h Chinese + `6px` gap) | `12月13日, 周日 4:20 凌晨` |

### Chinese Period Mapping (`12h` mode)

| 24h Range | Period | Example |
| --- | --- | --- |
| `00:00–05:59` | `凌晨` | `0:15 凌晨`, `4:20 凌晨` |
| `06:00–08:59` | `早上` | `7:30 早上` |
| `09:00–11:59` | `上午` | `10:00 上午` |
| `12:00–12:59` | `中午` | `12:30 中午` |
| `13:00–17:59` | `下午` | `3:45 下午` |
| `18:00–23:59` | `晚上` | `9:10 晚上` |

### Supported Settings

- **Locale-aware**: Activates automatically under `zh*` locales (`LC_TIME` / language list); falls back to upstream `Granite.DateTime` formatting and `12px` spacing on non-Chinese locales.
- **`clock-show-weekday`**: `12月13日, 周日` (on) / `12月13日` (off).
- **`clock-show-date`**: Hides date label cleanly via the native `Gtk.Revealer`.
- **`clock-show-seconds`**: Appends `:%02d` (e.g. `4:20:05 凌晨`).
- **`12h` / `24h`**: `4:20 凌晨` in `12h` mode; `04:20` in `24h` mode (toggleable in System Settings → Date & Time).
- **`ISO8601`**: Preserves `%F` (`2026-12-13`).
- **Spacing**: Tightens `date_label.margin_end` from `12px` to `6px` under Chinese locales so date and time read as one balanced top-bar unit.

---

## Build & Install / 编译与安装

```bash
cd wingpanel-datetime-zh
./build-and-install.sh
```

What it does:
1. Patches `src/Widgets/PanelLabel.vala` in upstream `elementary/wingpanel-indicator-datetime` (auto-adapting `ServerType` for Wingpanel 8.0.x or 9.x).
2. Builds `libdatetime.so` and runs `verify-format.py` against the compiled binary.
3. Saves the patched binary to `/usr/local/lib/wingpanel-9/libdatetime.so`, backs up the stock plugin to `/usr/local/lib/wingpanel-9/libdatetime.so.orig`, and atomically installs into `/usr/lib/wingpanel-9/libdatetime.so`.
4. Installs `/etc/pacman.d/hooks/90-wingpanel-datetime-zh.hook` so `pacman` updates to `wingpanel-indicator-datetime` automatically preserve the Chinese override.
5. Sets user time format to `12h` (AccountsService + GSettings) and restarts `io.elementary.wingpanel` (Gala respawns it automatically).

---

## Uninstall / 卸载还原

```bash
cd wingpanel-datetime-zh
./uninstall.sh
```
