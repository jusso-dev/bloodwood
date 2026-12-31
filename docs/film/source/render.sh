#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
browser=()
if [[ -n "${BROWSER_BIN:-}" ]]; then
  browser+=("--browser-executable=$BROWSER_BIN")
fi
remotion render index.tsx Bloodwood out/picture.mp4 --codec=h264 --pixel-format=yuv420p \
  --crf=16 --image-format=png --muted --concurrency="${JOBS:-7}" "${browser[@]}"
remotion still index.tsx Cover out/cover.png "${browser[@]}"
ffmpeg -v error -y -i out/picture.mp4 -i score.m4a -map 0:v:0 -map 1:a:0 \
  -c copy -movflags +faststart -metadata title="Bloodwood | Someone deleted Engineering" \
  -metadata comment="Lab demonstration. Original instrumental generated with OpenAI Sound." \
  out/bloodwood.mp4
ffmpeg -v error -xerror -i out/bloodwood.mp4 -f null -
