#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER_NAME="fade-hosts-helper"
HELPER_PATH="/usr/local/bin/$HELPER_NAME"
SUDOERS_PATH="/etc/sudoers.d/$HELPER_NAME"
SUDOERS_USER="$(id -un)"

cd "$ROOT_DIR"
swift build -c release --product "$HELPER_NAME"
BUILD_HELPER="$(swift build -c release --show-bin-path)/$HELPER_NAME"

sudo /usr/bin/install -d -o root -g wheel -m 0755 /usr/local/bin
sudo /usr/bin/install -o root -g wheel -m 0755 "$BUILD_HELPER" "$HELPER_PATH"

TMP_SUDOERS="$(mktemp)"
trap 'rm -f "$TMP_SUDOERS"' EXIT
cat >"$TMP_SUDOERS" <<EOF
$SUDOERS_USER ALL=(root) NOPASSWD: $HELPER_PATH
EOF

/usr/sbin/visudo -cf "$TMP_SUDOERS" >/dev/null
sudo /usr/bin/install -o root -g wheel -m 0440 "$TMP_SUDOERS" "$SUDOERS_PATH"

echo "Installed $HELPER_PATH"
echo "Installed $SUDOERS_PATH"
echo "Fade can now update /etc/hosts without prompting for your password."
