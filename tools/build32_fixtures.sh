#!/bin/bash
# Offline test data only. 24 fps average with 1/30 and 2/30 s holds.
set -eu
cd "$(dirname "$0")/../ios/LocalCutTests/Fixtures"
for seconds in 12 120; do
 ffmpeg -nostdin -hide_banner -loglevel error -f lavfi -i 'color=gray:size=320x192:rate=30' -f lavfi -i 'anullsrc=r=44100:cl=stereo' -t "$seconds" \
  -vf "select='not(eq(mod(n,5),2))'" -fps_mode passthrough -c:v libx265 -x265-params 'log-level=error:pools=1:frame-threads=1:keyint=48' -tag:v hvc1 \
  -pix_fmt yuv420p -color_range tv -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:a aac -y "source32-$seconds.mp4"
done
