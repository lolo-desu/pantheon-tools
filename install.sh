#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
SYSTEMD_USER_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/systemd/user"

echo "==> Installing Pantheon tools to ${BIN_DIR}..."
mkdir -p "${BIN_DIR}" "${SYSTEMD_USER_DIR}"

install -m 755 "${REPO_DIR}/pantheon-clip/pantheon-clip-daemon" "${BIN_DIR}/pantheon-clip-daemon"
install -m 755 "${REPO_DIR}/pantheon-clip/pantheon-clip-ui" "${BIN_DIR}/pantheon-clip-ui"
install -m 755 "${REPO_DIR}/pantheon-snip/pantheon-snip" "${BIN_DIR}/pantheon-snip"
install -m 755 "${REPO_DIR}/pantheon-snip/pantheon-pin" "${BIN_DIR}/pantheon-pin"

echo "==> Installing systemd user unit: pantheon-clip.service..."
install -m 644 "${REPO_DIR}/pantheon-clip/pantheon-clip.service" "${SYSTEMD_USER_DIR}/pantheon-clip.service"

if [[ -x "/usr/local/lib/xdg-desktop-portal-pantheon" ]]; then
    echo "==> Detected patched /usr/local/lib/xdg-desktop-portal-pantheon; installing no-flash.conf drop-in..."
    mkdir -p "${SYSTEMD_USER_DIR}/xdg-desktop-portal-pantheon.service.d"
    install -m 644 \
        "${REPO_DIR}/portal-no-flash/no-flash.conf" \
        "${SYSTEMD_USER_DIR}/xdg-desktop-portal-pantheon.service.d/no-flash.conf"
    PORTAL_DROPIN_INSTALLED=1
else
    PORTAL_DROPIN_INSTALLED=0
fi

if command -v systemctl >/dev/null 2>&1; then
    echo "==> Enabling and starting pantheon-clip.service..."
    systemctl --user daemon-reload
    systemctl --user enable --now pantheon-clip.service
    systemctl --user restart pantheon-clip.service
    if [[ "${PORTAL_DROPIN_INSTALLED}" -eq 1 ]]; then
        systemctl --user restart xdg-desktop-portal-pantheon.service || true
    fi
else
    echo "Warning: systemctl not found; skipping systemd user service activation." >&2
fi

echo
echo "==> Dependency check:"
missing=()
for bin in python3 wl-copy wl-paste xclip notify-send; do
    if ! command -v "$bin" >/dev/null 2>&1; then
        missing+=("$bin")
    fi
done
if ! python3 -c "import gi; gi.require_version('Gtk', '4.0'); import cairo, PIL, Xlib" >/dev/null 2>&1; then
    missing+=("python-gobject/gtk4/python-cairo/python-pillow/python-xlib")
fi
if (( ${#missing[@]} > 0 )); then
    echo "  Missing recommended dependencies: ${missing[*]}"
    echo "  On Arch / CachyOS:"
    echo "    sudo pacman -S --needed python-gobject gtk4 python-cairo python-xlib python-pillow wl-clipboard xclip libnotify"
    echo "    # Optional advanced annotation editor:"
    echo "    sudo pacman -S --needed satty"
else
    echo "  All core runtime dependencies look good!"
fi

if [[ "${PORTAL_DROPIN_INSTALLED}" -eq 0 ]]; then
    echo
    echo "==> Optional: Eliminate Gala's white screenshot flash"
    echo "    Run: ./portal-no-flash/build-no-flash-portal.sh"
fi

echo
echo "==> Recommended Pantheon Keyboard Shortcuts"
echo "    Open System Settings -> Keyboard -> Custom and add:"
echo "      • Super+V       -> ${BIN_DIR}/pantheon-clip-ui"
echo "      • Super+Shift+S -> ${BIN_DIR}/pantheon-snip"
echo "      • Super+Shift+P -> ${BIN_DIR}/pantheon-pin   (optional: pin clipboard image)"
echo
if [[ ":${PATH}:" != *":${BIN_DIR}:"* ]]; then
    echo "Note: ${BIN_DIR} is not currently in your \$PATH."
fi
echo "Done!"
