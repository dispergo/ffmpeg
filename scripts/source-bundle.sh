#!/bin/sh
set -eu
export LC_ALL=C

cd "$(dirname "$0")/.."
. build/ffmpeg/versions.env
. build/ffmpeg/sources.sh

[ "$#" -eq 1 ] || { echo "usage: $0 OUTPUT_DIRECTORY" >&2; exit 2; }
mkdir -p "$1"
output=$(cd "$1" && pwd)
bundle="dispergo-ffmpeg-$DISPERGO_FFMPEG_RELEASE-source"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/$bundle/build/ffmpeg" "$temp/$bundle/upstream"

cp build/ffmpeg/Dockerfile build/ffmpeg/debian-packages.lock build/ffmpeg/*.sh \
  build/ffmpeg/versions.env "$temp/$bundle/build/ffmpeg/"
cp README.md COPYING.GPLv2 "$temp/$bundle/"
cd "$temp/$bundle/upstream"

media_sources
glibc_sources
sha256sum ./* > SHA256SUMS
sha256sum -c SHA256SUMS

tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
  -cf "$temp/$bundle.tar" -C "$temp" "$bundle"
gzip -n -c "$temp/$bundle.tar" > "$output/$bundle.tar.gz"
cd "$output"
sha256sum "$bundle.tar.gz" > "$bundle.tar.gz.sha256"
