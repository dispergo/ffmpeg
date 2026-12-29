#!/bin/sh
# The build and the corresponding source archive use the same upstream files.
fetch() (
  url=$1
  name=${url##*/}
  curl -fsSL --connect-timeout 10 --max-time 180 --retry 3 "$url" -o "$name"
  printf '%s  %s\n' "$2" "$name" | sha256sum -c -
)

media_sources() {
  fetch "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" "$FFMPEG_SHA256"
  fetch "https://code.videolan.org/videolan/x264/-/archive/$X264_REVISION/x264-$X264_REVISION.tar.bz2" "$X264_SHA256"
  fetch "https://downloads.xiph.org/releases/opus/opus-$OPUS_VERSION.tar.gz" "$OPUS_SHA256"
  fetch "https://codeload.github.com/FFmpeg/nv-codec-headers/tar.gz/refs/tags/n$NV_HEADERS_VERSION" "$NV_HEADERS_SHA256"
  mv "n$NV_HEADERS_VERSION" "nv-codec-headers-n$NV_HEADERS_VERSION.tar.gz"
}

glibc_sources() {
  fetch "$GLIBC_POOL/glibc_$GLIBC_VERSION.dsc" "$GLIBC_DSC_SHA256"
  fetch "$GLIBC_POOL/glibc_${GLIBC_VERSION%%-*}.orig.tar.xz" "$GLIBC_ORIG_SHA256"
  fetch "$GLIBC_POOL/glibc_$GLIBC_VERSION.debian.tar.xz" "$GLIBC_DEBIAN_SHA256"
}
