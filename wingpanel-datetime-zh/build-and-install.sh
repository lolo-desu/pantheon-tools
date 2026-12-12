#!/usr/bin/env bash
# Build and install the Simplified Chinese Wingpanel datetime indicator plugin
# (e.g. "12月13日, 周日 4:20 凌晨") for elementary OS Pantheon 8 (wingpanel-9).
#
# - Stores the built binary at /usr/local/lib/wingpanel-9/libdatetime.so
# - Backs up stock /usr/lib/wingpanel-9/libdatetime.so to /usr/local/lib/wingpanel-9/libdatetime.so.orig
# - Installs a pacman PostTransaction hook (/etc/pacman.d/hooks/90-wingpanel-datetime-zh.hook)
#   so package upgrades automatically preserve the patched indicator
# - Optionally switches user clock format to 12h (AccountsService + GSettings)

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
UPSTREAM_REPO="${UPSTREAM_REPO:-https://github.com/elementary/wingpanel-indicator-datetime.git}"
UPSTREAM_REF="${UPSTREAM_REF:-main}"
SOURCE_DIR=""
SET_12H=1
RESTART_PANEL=1

while [[ $# -gt 0 ]]; do
    case "$1" in
        --source-dir)
            SOURCE_DIR="$2"
            shift 2
            ;;
        --no-12h)
            SET_12H=0
            shift
            ;;
        --no-restart)
            RESTART_PANEL=0
            shift
            ;;
        *)
            echo "Usage: $0 [--source-dir PATH] [--no-12h] [--no-restart]" >&2
            exit 2
            ;;
    esac
done

for cmd in git meson ninja valac pkg-config python3 patch; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Error: missing required build tool '$cmd'." >&2
        echo "On Arch/CachyOS: sudo pacman -S --needed git meson ninja vala base-devel pkgconf" >&2
        exit 1
    fi
done

INDICATORS_DIR="$(pkg-config --variable=indicatorsdir wingpanel-9)"
LOCAL_DIR="/usr/local/lib/$(basename "$INDICATORS_DIR")"
TARGET_SO="${INDICATORS_DIR}/libdatetime.so"
LOCAL_SO="${LOCAL_DIR}/libdatetime.so"
BACKUP_SO="${LOCAL_DIR}/libdatetime.so.orig"

WORKDIR="$(mktemp -d -t wingpanel-datetime-zh.XXXXXX)"
cleanup() {
    rm -rf "$WORKDIR"
}
trap cleanup EXIT

if [[ -n "$SOURCE_DIR" ]]; then
    echo "==> Copying upstream source from $SOURCE_DIR..."
    cp -a "$SOURCE_DIR" "$WORKDIR/src"
    rm -rf "$WORKDIR/src/build"
    # Reset any local edits if copying from a working git tree
    if [[ -d "$WORKDIR/src/.git" ]]; then
        git -C "$WORKDIR/src" checkout -- . 2>/dev/null || true
    fi
else
    echo "==> Cloning $UPSTREAM_REPO ($UPSTREAM_REF)..."
    git clone --depth 1 --branch "$UPSTREAM_REF" "$UPSTREAM_REPO" "$WORKDIR/src"
fi

echo "==> Applying wingpanel-datetime-zh.patch..."
patch -d "$WORKDIR/src" -p1 < "${SCRIPT_DIR}/wingpanel-datetime-zh.patch"

# Auto-adapt Wingpanel.ServerType vs Wingpanel.IndicatorManager.ServerType for Wingpanel 8.0.x vs 9.x
WINGPANEL_VAPI="/usr/share/vala/vapi/wingpanel-9.vapi"
if [[ -f "$WINGPANEL_VAPI" ]] && ! grep -q '^	public enum ServerType' "$WINGPANEL_VAPI"; then
    echo "==> Adapting Indicator.vala for Wingpanel 8.0.x (Wingpanel.IndicatorManager.ServerType)..."
    sed -i 's/Wingpanel\.ServerType/Wingpanel.IndicatorManager.ServerType/g' "$WORKDIR/src/src/Indicator.vala"
fi

echo "==> Building libdatetime.so..."
meson setup "$WORKDIR/build" "$WORKDIR/src" --prefix=/usr --buildtype=release
ninja -C "$WORKDIR/build" libdatetime.so

echo "==> Running unit verification on compiled libdatetime.so..."
python3 "${SCRIPT_DIR}/verify-format.py" "$WORKDIR/build/libdatetime.so"

echo "==> Installing to ${LOCAL_SO} and ${TARGET_SO}..."
sudo mkdir -p "$LOCAL_DIR"
if [[ -f "$TARGET_SO" && ! -f "$BACKUP_SO" ]]; then
    echo "    Backing up stock indicator to ${BACKUP_SO}"
    sudo install -m 755 "$TARGET_SO" "$BACKUP_SO"
fi

sudo install -m 755 "$WORKDIR/build/libdatetime.so" "$LOCAL_SO"
sudo install -m 755 "$LOCAL_SO" "${TARGET_SO}.zh.tmp"
sudo mv -f "${TARGET_SO}.zh.tmp" "$TARGET_SO"

if [[ -d /etc/pacman.d ]]; then
    echo "==> Installing pacman hook /etc/pacman.d/hooks/90-wingpanel-datetime-zh.hook..."
    sudo mkdir -p /etc/pacman.d/hooks
    sudo install -m 644 "${SCRIPT_DIR}/90-wingpanel-datetime-zh.hook" /etc/pacman.d/hooks/90-wingpanel-datetime-zh.hook
fi

if [[ "$SET_12H" -eq 1 ]]; then
    echo "==> Setting user time format to 12h (AccountsService + GSettings)..."
    if command -v gdbus >/dev/null 2>&1; then
        USER_OBJ="$(gdbus call --system \
            --dest org.freedesktop.Accounts \
            --object-path /org/freedesktop/Accounts \
            --method org.freedesktop.Accounts.FindUserByName "$(whoami)" 2>/dev/null \
            | sed -nE "s/.*'(\/org\/freedesktop\/Accounts\/[^']+)'.*/\1/p" || true)"
        if [[ -n "$USER_OBJ" ]]; then
            gdbus call --system \
                --dest org.freedesktop.Accounts \
                --object-path "$USER_OBJ" \
                --method org.freedesktop.DBus.Properties.Set \
                io.elementary.pantheon.AccountsService TimeFormat "<'12h'>" >/dev/null 2>&1 || true
        fi
    fi
    gsettings set org.gnome.desktop.interface clock-format '12h' 2>/dev/null || true
    gsettings set io.elementary.desktop.wingpanel.datetime clock-format '12h' 2>/dev/null || true
fi

if [[ "$RESTART_PANEL" -eq 1 ]]; then
    echo "==> Restarting io.elementary.wingpanel (Gala respawns it automatically)..."
    pkill -f '(^|/)io\.elementary\.wingpanel($| )' 2>/dev/null || true
fi

echo "==> Done! Live panel now displays natural Simplified Chinese date & time."
