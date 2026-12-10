#!/bin/bash
# Builds ime-watch and installs it as a launch agent that starts at login and is kept alive.
#
# Usage: ./install.sh [--uninstall]
#   (no option)    build + install + start
#   --uninstall    stop and remove everything this script installed
#
# No administrator password, accessibility permission or input-monitoring permission is needed:
# the watcher only reads and selects input sources through the public Carbon TIS API.

set -euo pipefail

LABEL="com.hnrobert.ime-doubao-watch"
INSTALL_DIR="${HOME}/.local/share/doubao-input-auto-revert"
PLIST_DIR="${HOME}/Library/LaunchAgents"
PLIST="${PLIST_DIR}/${LABEL}.plist"
DOMAIN="gui/$(id -u)"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

installed() { launchctl print "${DOMAIN}/${LABEL}" >/dev/null 2>&1; }

if [ "${1:-}" = "--uninstall" ]; then
  if installed; then
    launchctl bootout "${DOMAIN}/${LABEL}"
    echo "stopped ${LABEL}"
  fi
  rm -f "${PLIST}"
  rm -rf "${INSTALL_DIR}"
  echo "removed ${PLIST} and ${INSTALL_DIR}"
  exit 0
fi

if ! /usr/bin/xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found: install the Xcode Command Line Tools first (xcode-select --install)" >&2
  exit 1
fi

mkdir -p "${INSTALL_DIR}" "${PLIST_DIR}"
/usr/bin/swiftc -O -o "${INSTALL_DIR}/ime-watch" "${REPO_DIR}/src/ime-watch.swift"
/usr/bin/sed "s|@@INSTALL_DIR@@|${INSTALL_DIR}|g" \
  "${REPO_DIR}/launchd/${LABEL}.plist" > "${PLIST}"
/usr/bin/plutil -lint "${PLIST}" >/dev/null

# Restart cleanly whether or not an older copy is loaded.
if installed; then
  launchctl bootout "${DOMAIN}/${LABEL}" 2>/dev/null || true
  sleep 1
fi
launchctl bootstrap "${DOMAIN}" "${PLIST}"
sleep 2

if installed; then
  echo "installed and running: ${LABEL}"
  echo "  program: ${INSTALL_DIR}/ime-watch"
  echo "  agent:   ${PLIST}"
  echo "  log:     ${INSTALL_DIR}/ime-watch.log"
else
  echo "the agent did not start; check ${INSTALL_DIR}/ime-watch.err" >&2
  exit 1
fi
