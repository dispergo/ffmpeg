#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
. build/ffmpeg/versions.env

[ "$#" -eq 1 ] || { echo "usage: $0 OUTPUT_DIRECTORY" >&2; exit 2; }
mkdir -p "$1"
output=$(cd "$1" && pwd)
name="dispergo-ffmpeg-$DISPERGO_FFMPEG_RELEASE-source"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/$name/build/ffmpeg" "$temp/$name/upstream"

cp build/ffmpeg/Dockerfile build/ffmpeg/apk-packages.lock \
  build/ffmpeg/versions.env "$temp/$name/build/ffmpeg/"
cp README.md COPYING.GPLv2 "$temp/$name/"
cd "$temp/$name/upstream"

ffmpeg_archive="ffmpeg-$FFMPEG_VERSION.tar.xz"
x264_archive="x264-$X264_REVISION.tar.bz2"
opus_archive="opus-$OPUS_VERSION.tar.gz"

curl -fsSL --connect-timeout 10 --max-time 120 --retry 3 "https://ffmpeg.org/releases/$ffmpeg_archive" -o "$ffmpeg_archive"
curl -fsSL --connect-timeout 10 --max-time 120 --retry 3 "https://code.videolan.org/videolan/x264/-/archive/$X264_REVISION/$x264_archive" -o "$x264_archive"
curl -fsSL --connect-timeout 10 --max-time 120 --retry 3 "https://downloads.xiph.org/releases/opus/$opus_archive" -o "$opus_archive"

{
  printf '%s  %s\n' "$FFMPEG_SHA256" "$ffmpeg_archive"
  printf '%s  %s\n' "$X264_SHA256" "$x264_archive"
  printf '%s  %s\n' "$OPUS_SHA256" "$opus_archive"
} > SHA256SUMS
sha256sum -c SHA256SUMS

tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
  -cf "$temp/$name.tar" -C "$temp" "$name"
gzip -n -c "$temp/$name.tar" > "$output/$name.tar.gz"
cd "$output"
sha256sum "$name.tar.gz" > "$name.tar.gz.sha256"
