#!/usr/bin/env bash
# GitHub-hosted Ubuntu x86-64, no checkout or credentials required.
set -euo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
dest=$(mktemp -d /tmp/teum-public-v101.XXXXXXXX)
curl -fLsS --retry 3 https://github.com/2lab-ai/Teum/releases/download/v1.0.1/Teum-linux-x86_64.tar.gz -o "$dest/linux.tar.gz"
echo "0f8627340400f48442b96fef02408d48bff081647a485853b2124ef45c58e42f  $dest/linux.tar.gz" | sha256sum -c -
tar -C "$dest" -xzf "$dest/linux.tar.gz"
bash "$dir/run.sh" "$dest/Teum-linux-x86_64" "$PWD/teum-linux-capture"
ffmpeg -hide_banner -loglevel error -y -framerate 12.5 -i teum-linux-capture/frames/%04d.png \
  -vf 'format=yuv420p' -c:v libx264 -crf 16 -movflags +faststart -an \
  teum-linux-capture/teum-linux-v101.mp4
ffprobe -v error -select_streams v:0 -show_entries stream=width,height,nb_frames,duration \
  -of json teum-linux-capture/teum-linux-v101.mp4 > teum-linux-capture/video.json
