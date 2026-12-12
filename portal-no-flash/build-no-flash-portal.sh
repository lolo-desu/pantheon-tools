#!/usr/bin/env bash
# Build and install a patched xdg-desktop-portal-pantheon binary to /usr/local/lib/
# with Gala's full-screen white screenshot flash disabled (flash = false).
#
# Leaves system package files in /usr/lib/ untouched; uses a systemd user drop-in
# (~/.config/systemd/user/xdg-desktop-portal-pantheon.service.d/no-flash.conf).

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PORTALS_REPO="${PORTALS_REPO:-https://github.com/elementary/portals.git}"
PORTALS_REF="${PORTALS_REF:-}"
WORKDIR="$(mktemp -d -t pantheon-portal-no-flash.XXXXXX)"
cleanup() {
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

for cmd in git meson ninja valac python3; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Error: missing required build tool '$cmd'." >&2
        echo "On Arch/CachyOS: sudo pacman -S --needed git meson ninja vala base-devel" >&2
        exit 1
    fi
done

echo "==> Cloning elementary/portals into $WORKDIR..."
if [[ -n "$PORTALS_REF" ]]; then
    git clone --depth 1 --branch "$PORTALS_REF" "$PORTALS_REPO" "$WORKDIR/portals"
else
    git clone --depth 1 "$PORTALS_REPO" "$WORKDIR/portals"
fi

PORTAL_VALA="$WORKDIR/portals/src/Screenshot/Portal.vala"
if [[ ! -f "$PORTAL_VALA" ]]; then
    echo "Error: $PORTAL_VALA not found." >&2
    exit 1
fi

echo "==> Applying 3-line flash=false patch to src/Screenshot/Portal.vala..."
python3 - "$PORTAL_VALA" <<'PY'
import sys
from pathlib import Path

path = Path(sys.argv[1])
src = path.read_text(encoding="utf-8")

replacements = [
    (
        "screenshot_proxy.screenshot (grab_pointer, true, tmp_filename",
        "screenshot_proxy.screenshot (grab_pointer, false, tmp_filename",
    ),
    (
        "screenshot_proxy.screenshot_window (true, grab_pointer, true, tmp_filename",
        "screenshot_proxy.screenshot_window (true, grab_pointer, false, tmp_filename",
    ),
    (
        "screenshot_proxy.screenshot_area_with_cursor (x, y, width, height, grab_pointer, true, tmp_filename",
        "screenshot_proxy.screenshot_area_with_cursor (x, y, width, height, grab_pointer, false, tmp_filename",
    ),
]

patched = src
for old, new in replacements:
    if old not in patched:
        sys.stderr.write(f"Error: expected pattern not found in {path}:\n  {old}\n")
        sys.exit(1)
    patched = patched.replace(old, new, 1)

path.write_text(patched, encoding="utf-8")
PY

echo "==> Diff verification:"
git -C "$WORKDIR/portals" --no-pager diff src/Screenshot/Portal.vala

echo "==> Building with Meson & Ninja..."
meson setup "$WORKDIR/portals/build" "$WORKDIR/portals" --prefix=/usr/local --buildtype=release
ninja -C "$WORKDIR/portals/build" src/xdg-desktop-portal-pantheon

echo "==> Installing patched binary to /usr/local/lib/xdg-desktop-portal-pantheon (requires sudo)..."
sudo install -Dm755 \
    "$WORKDIR/portals/build/src/xdg-desktop-portal-pantheon" \
    /usr/local/lib/xdg-desktop-portal-pantheon

DROPIN_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/xdg-desktop-portal-pantheon.service.d"
echo "==> Installing systemd user drop-in to $DROPIN_DIR/no-flash.conf..."
mkdir -p "$DROPIN_DIR"
install -m644 "$SCRIPT_DIR/no-flash.conf" "$DROPIN_DIR/no-flash.conf"

echo "==> Reloading and restarting xdg-desktop-portal-pantheon.service..."
systemctl --user daemon-reload
systemctl --user restart xdg-desktop-portal-pantheon.service

echo "==> Done! Active ExecStart:"
systemctl --user cat xdg-desktop-portal-pantheon.service
