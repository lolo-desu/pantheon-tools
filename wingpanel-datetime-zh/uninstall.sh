#!/usr/bin/env bash
# Restore the stock Wingpanel datetime indicator and remove the pacman hook.

set -euo pipefail

INDICATORS_DIR="$(pkg-config --variable=indicatorsdir wingpanel-9 2>/dev/null || echo /usr/lib/wingpanel-9)"
LOCAL_DIR="/usr/local/lib/$(basename "$INDICATORS_DIR")"
TARGET_SO="${INDICATORS_DIR}/libdatetime.so"
LOCAL_SO="${LOCAL_DIR}/libdatetime.so"
BACKUP_SO="${LOCAL_DIR}/libdatetime.so.orig"

echo "==> Removing pacman hook..."
sudo rm -f /etc/pacman.d/hooks/90-wingpanel-datetime-zh.hook

if [[ -f "$BACKUP_SO" ]]; then
    echo "==> Restoring stock indicator from ${BACKUP_SO}..."
    sudo install -m 755 "$BACKUP_SO" "${TARGET_SO}.orig.tmp"
    sudo mv -f "${TARGET_SO}.orig.tmp" "$TARGET_SO"
    sudo rm -f "$BACKUP_SO" "$LOCAL_SO"
else
    echo "Warning: backup ${BACKUP_SO} not found." >&2
    echo "Reinstall the stock package with: sudo pacman -S wingpanel-indicator-datetime" >&2
    sudo rm -f "$LOCAL_SO"
fi

echo "==> Restarting io.elementary.wingpanel..."
pkill -f '(^|/)io\.elementary\.wingpanel($| )' 2>/dev/null || true

echo "==> Restored."
