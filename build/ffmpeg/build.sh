#!/bin/sh
set -eu
. /build/versions.env
export SOURCE_DATE_EPOCH
jobs=$(getconf _NPROCESSORS_ONLN)
prefix=
case "$TARGETARCH" in
  amd64) host=x86_64-linux-gnu; loader=ld-linux-x86-64.so.2 ;;
  arm64) host=aarch64-linux-gnu; loader=ld-linux-aarch64.so.1 ;;
  *) exit 1 ;;
esac
if [ "$BUILDARCH" != "$TARGETARCH" ]; then prefix="$host-"; fi

mkdir -p /out/licenses/x264 /out/licenses/opus /out/licenses/nv-codec-headers /out/licenses/ffmpeg
tar -xf "x264-$X264_REVISION.tar.bz2"
(
  cd "x264-$X264_REVISION"
  ./configure --host="$host" --cross-prefix="$prefix" --prefix=/opt/x264 \
    --enable-static --enable-pic --disable-cli --disable-opencl --bit-depth=8
  make -j"$jobs"
  make install
  cp COPYING /out/licenses/x264/
)

tar -xf "opus-$OPUS_VERSION.tar.gz"
(
  cd "opus-$OPUS_VERSION"
  ./configure --host="$host" --build="$(gcc -dumpmachine)" --prefix=/opt/opus \
    --disable-shared --enable-static --with-pic --disable-dependency-tracking \
    --disable-doc --disable-extra-programs --disable-qext --disable-custom-modes \
    --disable-opus-custom-api --disable-dred --disable-deep-plc --disable-osce \
    --disable-osce-training-data --disable-lossgen
  make -j"$jobs"
  make install
  cp COPYING /out/licenses/opus/
)

tar -xf "nv-codec-headers-n$NV_HEADERS_VERSION.tar.gz"
(
  cd "nv-codec-headers-n$NV_HEADERS_VERSION"
  make PREFIX=/opt/nv install
  for header in include/ffnvcodec/*.h; do
    sed -n '1,/\*\//p' "$header" > "/out/licenses/nv-codec-headers/${header##*/}.txt"
  done
)

tar -xf "ffmpeg-$FFMPEG_VERSION.tar.xz"
cd "ffmpeg-$FFMPEG_VERSION"
set --
if [ -z "$prefix" ]; then
  # Native configure runs test programs with the final interpreter path.
  mkdir -p /opt/ffmpeg
  ln -s "/usr/lib/$host" /opt/ffmpeg/lib
else
  set -- --enable-cross-compile --arch=aarch64 --target-os=linux --cross-prefix="$prefix"
fi
# Link codecs statically. glibc loads the host driver only for NVIDIA jobs.
# RPATH also locates the legacy glibc SONAMEs needed by the driver's own DSOs.
export PKG_CONFIG_LIBDIR=/opt/x264/lib/pkgconfig:/opt/opus/lib/pkgconfig:/opt/nv/lib/pkgconfig
./configure "$@" --pkg-config=pkg-config --pkg-config-flags=--static \
  --prefix=/opt/ffmpeg --extra-version="dispergo-$DISPERGO_FFMPEG_RELEASE" \
  --extra-cflags='-I/opt/x264/include -I/opt/opus/include' \
  --extra-ldflags="-L/opt/x264/lib -L/opt/opus/lib -Wl,--dynamic-linker=/opt/ffmpeg/lib/$loader -Wl,--disable-new-dtags,-rpath,/opt/ffmpeg/lib" \
  --extra-libs='-lpthread -lm' \
  --disable-autodetect --disable-debug --disable-doc --disable-everything \
  --disable-network --disable-shared --enable-static --enable-ffmpeg \
  --disable-ffplay --disable-ffprobe --enable-gpl --enable-libopus --enable-libx264 \
  --enable-ffnvcodec --enable-nvenc --enable-nvdec --enable-hwaccel=h264_nvdec,hevc_nvdec \
  --enable-avcodec --enable-avdevice --enable-avfilter --enable-avformat \
  --enable-swresample --enable-swscale --enable-protocol=pipe --enable-indev=lavfi \
  --enable-demuxer=aac,h264,hevc,mpegts,pcm_s16le,rawvideo \
  --enable-muxer=mpegts,null,opus,rawvideo \
  --enable-decoder=aac,aac_latm,h264,hevc,mp2,mp3,pcm_s16le,rawvideo,wrapped_avframe \
  --enable-encoder=aac,libopus,libx264,h264_nvenc,rawvideo \
  --enable-parser=aac,aac_latm,h264,hevc,mpegaudio \
  --enable-filter="$FFMPEG_FILTERS" || { tail -n 100 ffbuild/config.log; exit 1; }
for feature in H264_NVENC_ENCODER H264_NVDEC_HWACCEL HEVC_NVDEC_HWACCEL; do
  grep -Fx "#define CONFIG_$feature 1" config_components.h
done
make -j"$jobs" ffmpeg
"${prefix}strip" -o /out/ffmpeg ffmpeg
cp COPYING.GPLv2 LICENSE.md /out/licenses/ffmpeg/
