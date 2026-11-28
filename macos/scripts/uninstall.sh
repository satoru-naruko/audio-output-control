#!/bin/bash
# Removes Audio Output Control installed by the .pkg installer.
# Usage: sudo "/Applications/AudioOutputControl.app/Contents/Resources/uninstall.sh"
set -u

if [ "$(id -u)" -ne 0 ]; then
    echo "Please run with sudo:"
    echo "  sudo \"$0\""
    exit 1
fi

LABEL="io.github.satoru-naruko.AudioOutputControl"
USER_NAME="${SUDO_USER:-$(/usr/bin/stat -f%Su /dev/console)}"
USER_HOME="$(/usr/bin/dscl . -read "/Users/$USER_NAME" NFSHomeDirectory 2>/dev/null | /usr/bin/awk '{print $2}')"

/usr/bin/pkill -x AudioOutputControl 2>/dev/null || true

if [ -n "$USER_HOME" ]; then
    rm -f "$USER_HOME/Library/LaunchAgents/$LABEL.plist"
fi
rm -f /usr/local/bin/audio-output-control
rm -rf /Applications/AudioOutputControl.app
/usr/sbin/pkgutil --forget "$LABEL" >/dev/null 2>&1 || true
/usr/sbin/pkgutil --forget "$LABEL.login" >/dev/null 2>&1 || true

echo "Audio Output Control has been removed."
if [ -n "$USER_HOME" ]; then
    echo "Settings were kept: $USER_HOME/Library/Application Support/AudioOutputControl"
    echo "(delete that folder manually if you no longer need it)"
fi
