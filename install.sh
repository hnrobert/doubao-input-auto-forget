#!/bin/bash
# Builds ime-watch and installs it as a launch agent that starts at login and is kept alive.
#
# Usage: ./install.sh [--target ID | --list]
#   (no option)     choose the target input source in a picker, then build + install + start
#   --target ID     use the given input source as the target without opening the picker
#   --list          print enabled input sources (id<TAB>name) and exit
#
# The target is the input source the watcher switches to (and straight back out of) whenever the
# input source goes from Doubao to ABC, so that the next Caps Lock press returns to it instead of
# Doubao. It is the system Pinyin - Simplified unless another one is chosen. Without a terminal to
# ask in, the target of an existing installation is kept.
#
# Uninstall with ./uninstall.sh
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
WATCHER="${INSTALL_DIR}/ime-watch"
ABC="com.apple.keylayout.ABC"

TARGET_ID=""
LIST_ONLY=0
case "${1:-}" in
  "") ;;
  --target)
    [ $# -eq 2 ] || { echo "usage: ./install.sh [--target ID | --list]" >&2; exit 2; }
    TARGET_ID="$2" ;;
  --list)
    [ $# -eq 1 ] || { echo "usage: ./install.sh [--target ID | --list]" >&2; exit 2; }
    LIST_ONLY=1 ;;
  --uninstall)
    echo "uninstall has moved to ./uninstall.sh" >&2
    exit 1 ;;
  *) echo "unknown option: $1 (usage: ./install.sh [--target ID | --list])" >&2; exit 2 ;;
esac

installed() { launchctl print "${DOMAIN}/${LABEL}" >/dev/null 2>&1; }

# The target of an existing installation, so that the picker pre-selects it.
current_target() {
  [ -f "${PLIST}" ] || return 0
  /usr/libexec/PlistBuddy -c "Print :ProgramArguments" "${PLIST}" 2>/dev/null |
    /usr/bin/awk '$1 == "--target" { if (getline > 0) { sub(/^[[:space:]]+/, ""); print } exit }'
}

# XML-escape, then escape sed replacement characters (\, |, &) for s|...|...|.
xml_sed_escape() {
  /usr/bin/printf '%s' "$1" |
    /usr/bin/sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/[\\|&]/\\&/g'
}

if ! /usr/bin/xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found: install the Xcode Command Line Tools first (xcode-select --install)" >&2
  exit 1
fi

# Compile to a temporary binary first so cancelling the picker leaves the system untouched.
TMP_BIN="$(mktemp "${TMPDIR:-/tmp}/ime-watch.XXXXXX")"
trap 'rm -f "${TMP_BIN}"' EXIT
if [ "${LIST_ONLY}" -eq 0 ] && [ -t 2 ]; then
  printf 'building ime-watch...\r' >&2
fi
/usr/bin/swiftc -O -o "${TMP_BIN}" "${REPO_DIR}/src/ime-watch.swift"
if [ "${LIST_ONLY}" -eq 0 ] && [ -t 2 ]; then
  printf '\033[2K\r' >&2
fi

if [ "${LIST_ONLY}" -eq 1 ]; then
  "${TMP_BIN}" --list
  exit 0
fi

# Both print "id<TAB>name"; the picker exits with 130 when cancelled.
if [ -n "${TARGET_ID}" ]; then
  CHOICE="$("${TMP_BIN}" --check "${TARGET_ID}")"
else
  CHOICE="$("${TMP_BIN}" --pick --current "$(current_target)")"
fi
TARGET_ID="${CHOICE%%$'\t'*}"
echo "target input source: ${CHOICE#*$'\t'} (${TARGET_ID})"

if ! "${TMP_BIN}" --list | /usr/bin/cut -f1 | /usr/bin/grep -Fxq "${ABC}"; then
  echo "warning: ABC (${ABC}) is not enabled. Add it under System Settings > Keyboard > Input Sources;" \
    "the watcher starts by itself once it is there." >&2
fi

mkdir -p "${INSTALL_DIR}" "${PLIST_DIR}"
/usr/bin/install -m 755 "${TMP_BIN}" "${WATCHER}"

/usr/bin/sed -e "s|@@INSTALL_DIR@@|$(xml_sed_escape "${INSTALL_DIR}")|g" \
  -e "s|@@TARGET_ID@@|$(xml_sed_escape "${TARGET_ID}")|g" \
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
  echo "  program: ${WATCHER}"
  echo "  agent:   ${PLIST}"
  echo "  log:     ${INSTALL_DIR}/ime-watch.log"
else
  echo "the agent did not start; check ${INSTALL_DIR}/ime-watch.err" >&2
  exit 1
fi
