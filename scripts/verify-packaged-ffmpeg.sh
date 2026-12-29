#!/bin/sh
set -eu

usage() {
  echo "usage: $0 IMAGE" >&2
  exit 2
}

assert_exact_components() {
  label=$1
  actual_file=$2
  shift 2
  printf '%s\n' "$@" | sort > "$temp_dir/expected-components"
  if ! diff -u "$temp_dir/expected-components" "$actual_file"; then
    echo "unexpected $label in the packaged FFmpeg binary" >&2
    exit 1
  fi
}

assert_build_flag() {
  flag=$1
  if ! grep -F -- "$flag" "$temp_dir/buildconf" >/dev/null; then
    echo "missing FFmpeg configure flag: $flag" >&2
    exit 1
  fi
}

[ "$#" -eq 1 ] || usage

image=$1
platform=${FFMPEG_VERIFY_PLATFORM:-linux/amd64}

. build/ffmpeg/versions.env

temp_dir=$(mktemp -d)
container=
cleanup() {
  if [ -n "$container" ]; then
    docker rm "$container" >/dev/null 2>&1 || true
  fi
  rm -rf "$temp_dir"
}
trap cleanup EXIT HUP INT TERM

case "$platform" in
  linux/amd64) loader=ld-linux-x86-64.so.2; libc_hash=$GLIBC_AMD64_SHA256 ;;
  linux/arm64) loader=ld-linux-aarch64.so.1; libc_hash=$GLIBC_ARM64_SHA256 ;;
  *) echo "unsupported verification platform: $platform" >&2; exit 1 ;;
esac

# Exercise the exact image with no host libraries or GPU.
run_ffmpeg() {
  if [ -n "${FFMPEG_VERIFY_QEMU:-}" ]; then
    set -- --mount "type=bind,src=$FFMPEG_VERIFY_QEMU,dst=/qemu,readonly" \
      --entrypoint /qemu "$image" /ffmpeg "$@"
  else
    set -- "$image" "$@"
  fi
  docker run --rm -i --network none --read-only --user 65532:65532 --platform "$platform" "$@"
}

container=$(docker create --platform "$platform" "$image")
for path in ffmpeg build-info.txt licenses SOURCE.txt; do
  docker cp "$container:/$path" "$temp_dir/$path"
done
docker export "$container" > "$temp_dir/rootfs.tar"
tar -tf "$temp_dir/rootfs.tar" \
  | sed '/\/$/d' \
  | grep -Ev '^(\.dockerenv|dev/console|etc/(hostname|hosts|mtab|resolv\.conf))$' \
  | sort > "$temp_dir/actual-files"
printf '%s\n' \
  SOURCE.txt build-info.txt ffmpeg \
  "lib/$loader" lib/libc.so.6 lib/libdl.so.2 lib/libm.so.6 lib/libpthread.so.0 lib/librt.so.1 \
  licenses/ffmpeg/COPYING.GPLv2 licenses/ffmpeg/LICENSE.md \
  licenses/glibc/LGPL-2.1 licenses/glibc/copyright \
  licenses/nv-codec-headers/dynlink_cuda.h.txt \
  licenses/nv-codec-headers/dynlink_cuviddec.h.txt \
  licenses/nv-codec-headers/dynlink_loader.h.txt \
  licenses/nv-codec-headers/dynlink_nvcuvid.h.txt \
  licenses/nv-codec-headers/nvEncodeAPI.h.txt \
  licenses/opus/COPYING licenses/x264/COPYING opt/ffmpeg/lib \
  | sort > "$temp_dir/expected-files"
diff -u "$temp_dir/expected-files" "$temp_dir/actual-files"

grep -Fqx "dispergo-ffmpeg-$DISPERGO_FFMPEG_RELEASE-source.tar.gz" "$temp_dir/SOURCE.txt"
for notice in "$temp_dir"/licenses/nv-codec-headers/*.txt; do
  grep -q 'Permission is hereby granted' "$notice"
done
for expected in \
  "dispergo-ffmpeg-release=$DISPERGO_FFMPEG_RELEASE" \
  "ffmpeg-version=$FFMPEG_VERSION" \
  "ffmpeg-sha256=$FFMPEG_SHA256" \
  "x264-revision=$X264_REVISION" \
  "x264-sha256=$X264_SHA256" \
  "opus-version=$OPUS_VERSION" \
  "opus-sha256=$OPUS_SHA256" \
  "nv-headers-version=$NV_HEADERS_VERSION" \
  "nv-headers-sha256=$NV_HEADERS_SHA256" \
  "glibc-version=$GLIBC_VERSION" \
  "glibc-sha256=$libc_hash" \
  "debian-packages-sha256=$(sha256sum build/ffmpeg/debian-packages.lock | cut -d ' ' -f 1)" \
  "source-date-epoch=$SOURCE_DATE_EPOCH"
do
  grep -Fx -- "$expected" "$temp_dir/build-info.txt" >/dev/null
done

image_version=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.version" }}' "$image")
image_revision=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$image")
image_license=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.licenses" }}' "$image")
image_entrypoint=$(docker image inspect --format '{{ json .Config.Entrypoint }}' "$image")
[ "$image_version" = "$DISPERGO_FFMPEG_RELEASE" ]
printf '%s\n' "$image_revision" | grep -Eq '^[0-9a-f]{40}(-dirty)?$'
grep -Fx "repository-revision=$image_revision" "$temp_dir/build-info.txt" >/dev/null
[ "$image_license" = GPL-2.0-or-later ]
[ "$image_entrypoint" = '["/ffmpeg"]' ]

docker rm "$container" >/dev/null
container=

readelf -l "$temp_dir/ffmpeg" | grep -F "interpreter: /opt/ffmpeg/lib/$loader]"
case "$platform" in
  linux/amd64) file "$temp_dir/ffmpeg" | grep -q 'x86-64' ;;
  linux/arm64) file "$temp_dir/ffmpeg" | grep -Eq 'ARM aarch64|ARM64' ;;
  *) echo "unsupported verification platform: $platform" >&2; exit 1 ;;
esac
run_ffmpeg -hide_banner -version \
  | grep -F "ffmpeg version ${FFMPEG_VERSION}-dispergo-${DISPERGO_FFMPEG_RELEASE}" >/dev/null

run_ffmpeg -hide_banner -buildconf \
  | tr -d "'" > "$temp_dir/buildconf" 2>&1
if grep -Fq -- '--enable-nonfree' "$temp_dir/buildconf"; then
  echo 'Refusing a nonfree FFmpeg build' >&2
  exit 1
fi
run_ffmpeg -hide_banner -hwaccels | grep -Fx cuda
for flag in \
  --disable-autodetect \
  --disable-everything \
  --disable-network \
  --disable-shared \
  --enable-static \
  --enable-gpl \
  --enable-libopus \
  --enable-libx264 \
  --enable-ffnvcodec \
  --enable-nvenc \
  --enable-nvdec \
  --enable-hwaccel=h264_nvdec,hevc_nvdec \
  --enable-protocol=pipe \
  --enable-indev=lavfi \
  --enable-demuxer=aac,h264,hevc,mpegts,pcm_s16le,rawvideo \
  --enable-muxer=mpegts,null,opus,rawvideo \
  --enable-decoder=aac,aac_latm,h264,hevc,mp2,mp3,pcm_s16le,rawvideo,wrapped_avframe \
  --enable-encoder=aac,libopus,libx264,h264_nvenc,rawvideo \
  --enable-parser=aac,aac_latm,h264,hevc,mpegaudio \
  --enable-filter=aformat,aresample,format,fps,hwdownload,scale,testsrc2,yadif
do
  assert_build_flag "$flag"
done

run_ffmpeg -hide_banner -protocols > "$temp_dir/protocols" 2>&1
awk 'NF == 1 && $1 != "Input:" && $1 != "Output:" { print $1 }' \
  "$temp_dir/protocols" | sort > "$temp_dir/components"
assert_exact_components protocols "$temp_dir/components" pipe pipe

run_ffmpeg -hide_banner -encoders > "$temp_dir/list" 2>&1
awk 'length($1) == 6 && $1 ~ /^[VAS]/ && $2 != "=" { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components encoders "$temp_dir/components" aac h264_nvenc libopus libx264 rawvideo

run_ffmpeg -hide_banner -decoders > "$temp_dir/list" 2>&1
awk 'length($1) == 6 && $1 ~ /^[VAS]/ && $2 != "=" { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components decoders "$temp_dir/components" \
  aac aac_latm h264 hevc mp2 mp3 pcm_s16le rawvideo wrapped_avframe

run_ffmpeg -hide_banner -demuxers > "$temp_dir/list" 2>&1
awk '$1 == "D" { if ($2 == "d") print $3; else print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components demuxers "$temp_dir/components" \
  aac h264 hevc lavfi mpegts rawvideo s16le

run_ffmpeg -hide_banner -muxers > "$temp_dir/list" 2>&1
awk '$1 == "E" { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components muxers "$temp_dir/components" \
  adts latm mpegts null ogg opus rawvideo

run_ffmpeg -hide_banner -bsfs > "$temp_dir/list" 2>&1
awk 'NF == 1 { print $1 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components bitstream-filters "$temp_dir/components" \
  aac_adtstoasc h264_mp4toannexb hevc_mp4toannexb sink source vvc_mp4toannexb

run_ffmpeg -hide_banner -filters > "$temp_dir/list" 2>&1
awk 'length($1) == 2 { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components filters "$temp_dir/components" \
  abuffer abuffersink aformat alphamerge anull aresample atrim buffer buffersink crop \
  format fps hflip hwdownload null rotate scale testsrc2 transpose trim vflip yadif

# Exercise the packaged encoder, muxer, demuxer and decoder over pipes.
run_ffmpeg -hide_banner -loglevel error -nostdin \
  -f lavfi -i testsrc2=size=128x72:rate=30 -t 0.3 \
  -vf scale=64:36,yadif -c:v libx264 -f mpegts pipe:1 > "$temp_dir/video.ts"
run_ffmpeg -hide_banner -loglevel error -nostdin \
  -f mpegts -i pipe:0 -frames:v 1 -pix_fmt rgb24 -f rawvideo pipe:1 \
  < "$temp_dir/video.ts" > "$temp_dir/frame.rgb"
[ "$(wc -c < "$temp_dir/frame.rgb")" -eq 6912 ]

dd if=/dev/zero bs=960 count=4 2>/dev/null | \
  run_ffmpeg -hide_banner -loglevel error -nostdin \
    -f s16le -ar 48000 -ac 1 -i pipe:0 -c:a libopus -f opus pipe:1 \
    > "$temp_dir/audio.opus"
grep -aFq OpusHead "$temp_dir/audio.opus"

# Require a real decode and encode when testing a native NVIDIA host.
if [ "${FFMPEG_VERIFY_GPU:-0}" = 1 ]; then
  [ -z "${FFMPEG_VERIFY_QEMU:-}" ] || { echo "GPU test requires native execution" >&2; exit 1; }
  run_ffmpeg -v error -f lavfi -i testsrc2=size=320x240:rate=25 -frames:v 25 \
    -c:v libx264 -pix_fmt yuv420p -f mpegts pipe:1 > "$temp_dir/source.ts"
  docker run --rm -i --network none --read-only --user 65532:65532 \
    --platform "$platform" --gpus all "$image" -v error -xerror \
    -hwaccel cuda -hwaccel_output_format cuda -f mpegts -i pipe:0 \
    -c:v h264_nvenc -preset p1 -tune ull -bf 0 -f mpegts pipe:1 \
    < "$temp_dir/source.ts" > "$temp_dir/encoded.ts"
  run_ffmpeg -v error -xerror -f mpegts -i pipe:0 -pix_fmt yuv420p -f rawvideo pipe:1 \
    < "$temp_dir/encoded.ts" > "$temp_dir/decoded.yuv"
  [ "$(wc -c < "$temp_dir/decoded.yuv")" -eq $((320 * 240 * 3 / 2 * 25)) ]
  echo "H.264 NVDEC and NVENC passed (25 frames)."
fi
