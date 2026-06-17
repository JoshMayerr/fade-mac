#!/usr/bin/env bash
set -euo pipefail

HELPER_NAME="fade-hosts-helper"

sudo /bin/rm -f "/usr/local/bin/$HELPER_NAME"
sudo /bin/rm -f "/etc/sudoers.d/$HELPER_NAME"

echo "Removed Fade hosts helper and sudoers rule."
