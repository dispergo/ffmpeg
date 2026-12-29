#!/bin/sh
set -eu
. /build/versions.env
. /build/sources.sh
[ "$VERSION" = "$DISPERGO_FFMPEG_RELEASE" ] || { echo "Expected VERSION=$DISPERGO_FFMPEG_RELEASE" >&2; exit 1; }
case "$TARGETARCH" in
  amd64) host=x86_64-linux-gnu; loader=ld-linux-x86-64.so.2; hash=$GLIBC_AMD64_SHA256 ;;
  arm64) host=aarch64-linux-gnu; loader=ld-linux-aarch64.so.1; hash=$GLIBC_ARM64_SHA256 ;;
  *) exit 1 ;;
esac
pkg="libc6_${GLIBC_VERSION}_$TARGETARCH.deb"
fetch "$GLIBC_POOL/$pkg" "$hash"
dpkg-deb -x "$pkg" /libc
mkdir -p /out/lib /out/opt/ffmpeg /out/licenses/glibc
# / is also a complete bundle when copied or mounted at /opt/ffmpeg.
ln -s ../../lib /out/opt/ffmpeg/lib
for lib in "$loader" libc.so.6 libm.so.6 libdl.so.2 libpthread.so.0 librt.so.1; do
  cp -L "/libc/usr/lib/$host/$lib" /out/lib/
done
cp /libc/usr/share/doc/libc6/copyright /usr/share/common-licenses/LGPL-2.1 /out/licenses/glibc/
readelf -l /out/ffmpeg | grep -F "interpreter: /opt/ffmpeg/lib/$loader]"
{
  printf 'dispergo-ffmpeg-release=%s\n' "$DISPERGO_FFMPEG_RELEASE"
  printf 'ffmpeg-version=%s\nffmpeg-sha256=%s\n' "$FFMPEG_VERSION" "$FFMPEG_SHA256"
  printf 'x264-revision=%s\nx264-sha256=%s\n' "$X264_REVISION" "$X264_SHA256"
  printf 'opus-version=%s\nopus-sha256=%s\n' "$OPUS_VERSION" "$OPUS_SHA256"
  printf 'nv-headers-version=%s\nnv-headers-sha256=%s\n' "$NV_HEADERS_VERSION" "$NV_HEADERS_SHA256"
  printf 'glibc-version=%s\nglibc-sha256=%s\n' "$GLIBC_VERSION" "$hash"
  printf 'debian-packages-sha256=%s\n' "$(sha256sum /build/debian-packages.lock | cut -d ' ' -f 1)"
  printf 'source-date-epoch=%s\nrepository-revision=%s\n' "$SOURCE_DATE_EPOCH" "$REVISION"
  grep '^FFMPEG_CONFIGURATION=' "/src/ffmpeg-$FFMPEG_VERSION/ffbuild/config.mak"
} > /out/build-info.txt
cat > /out/SOURCE.txt <<END
FFmpeg $DISPERGO_FFMPEG_RELEASE is a separate executable under GPL-2.0-or-later.
The licenses directory contains the notices for FFmpeg and its dependencies.
The NVIDIA driver is provided by the host.
Corresponding source archive for this version
dispergo-ffmpeg-$DISPERGO_FFMPEG_RELEASE-source.tar.gz
END
case "$REVISION" in
  *-dirty|unknown) echo 'Local build. The source archive is supplied alongside the image.' ;;
  *) echo "https://github.com/dispergo/ffmpeg/releases/download/$DISPERGO_FFMPEG_RELEASE/dispergo-ffmpeg-$DISPERGO_FFMPEG_RELEASE-source.tar.gz" ;;
esac >> /out/SOURCE.txt
