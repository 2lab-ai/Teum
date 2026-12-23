#!/usr/bin/env bash
# Kill the packaged Linux app while it records, and check the next start. Runs on a throwaway Linux machine:
# it starts a sound server and makes a virtual device the default microphone.
set -euo pipefail
cd "$(dirname "$0")/../.."
app=${1:-build/desktop/Teum-linux-x86_64/Teum}
export WEBKIT_DISABLE_DMABUF_RENDERER=1 LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11 GDK_SCALE=1
pulseaudio --start --exit-idle-time=-1
pactl load-module module-null-sink sink_name=voice >/dev/null
pactl set-default-source voice.monitor
gst-launch-1.0 -q audiotestsrc is-live=true freq=440 volume=0.4 ! audioconvert ! pulsesink device=voice &
tone=$!
trap 'kill "$tone" 2>/dev/null || true; pulseaudio --kill || true' EXIT
timeout 300 dbus-run-session -- xvfb-run -a -s '-screen 0 1280x800x24' \
    /usr/bin/python3 tools/tests/linux_recovery.py "$app" "$PWD/build/linux-recovery.png"
