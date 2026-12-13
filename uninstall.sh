#!/bin/bash
# Stops the launch agent installed by install.sh and removes everything it installed.
#
# Usage: ./uninstall.sh

set -euo pipefail

LABEL="com.hnrobert.ime-doubao-watch"
INSTALL_DIR="${HOME}/.local/share/doubao-input-auto-revert"
PLIST_DIR="${HOME}/Library/LaunchAgents"
PLIST="${PLIST_DIR}/${LABEL}.plist"
DOMAIN="gui/$(id -u)"

if launchctl print "${DOMAIN}/${LABEL}" >/dev/null 2>&1; then
  launchctl bootout "${DOMAIN}/${LABEL}"
  echo "stopped ${LABEL}"
else
  echo "${LABEL} is not loaded"
fi
rm -f "${PLIST}"
rm -rf "${INSTALL_DIR}"
echo "removed ${PLIST} and ${INSTALL_DIR}"
