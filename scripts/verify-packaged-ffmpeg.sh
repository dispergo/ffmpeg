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

container=$(docker create --platform "$platform" "$image")
docker cp "$container:/ffmpeg" "$temp_dir/ffmpeg"
chmod 0755 "$temp_dir/ffmpeg"

docker cp "$container:/build-info.txt" "$temp_dir/build-info.txt"
docker cp "$container:/licenses" "$temp_dir/licenses"
docker export "$container" > "$temp_dir/rootfs.tar"
tar -tf "$temp_dir/rootfs.tar" \
  | sed '/\/$/d' \
  | grep -Ev '^(\.dockerenv|dev/console|etc/(hostname|hosts|mtab|resolv\.conf))$' \
  | sort > "$temp_dir/actual-files"
printf '%s\n' \
  build-info.txt \
  ffmpeg \
  licenses/ffmpeg/COPYING.GPLv2 \
  licenses/ffmpeg/LICENSE.md \
  licenses/opus/COPYING \
  licenses/x264/COPYING \
  > "$temp_dir/expected-files"
diff -u "$temp_dir/expected-files" "$temp_dir/actual-files"

for expected in \
  "dispergo-ffmpeg-release=$DISPERGO_FFMPEG_RELEASE" \
  "ffmpeg-version=$FFMPEG_VERSION" \
  "ffmpeg-sha256=$FFMPEG_SHA256" \
  "x264-revision=$X264_REVISION" \
  "x264-sha256=$X264_SHA256" \
  "opus-version=$OPUS_VERSION" \
  "opus-sha256=$OPUS_SHA256" \
  "apk-packages-sha256=$(sha256sum build/ffmpeg/apk-packages.lock | cut -d ' ' -f 1)" \
  "source-date-epoch=$SOURCE_DATE_EPOCH"
do
  grep -Fx -- "$expected" "$temp_dir/build-info.txt" >/dev/null
done
grep -Eq '^repository-revision=[0-9a-f]{40}$' "$temp_dir/build-info.txt"

image_version=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.version" }}' "$image")
image_revision=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$image")
image_license=$(docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.licenses" }}' "$image")
image_entrypoint=$(docker image inspect --format '{{ json .Config.Entrypoint }}' "$image")
[ "$image_version" = "$DISPERGO_FFMPEG_RELEASE" ]
printf '%s\n' "$image_revision" | grep -Eq '^[0-9a-f]{40}$'
[ "$image_license" = GPL-2.0-or-later ]
[ "$image_entrypoint" = '["/ffmpeg"]' ]

docker rm "$container" >/dev/null
container=

file "$temp_dir/ffmpeg" | grep -Eq 'statically linked|static-pie linked'
case "$platform" in
  linux/amd64) file "$temp_dir/ffmpeg" | grep -q 'x86-64' ;;
  linux/arm64) file "$temp_dir/ffmpeg" | grep -Eq 'ARM aarch64|ARM64' ;;
  *) echo "unsupported verification platform: $platform" >&2; exit 1 ;;
esac
"$temp_dir/ffmpeg" -hide_banner -version \
  | grep -F "ffmpeg version ${FFMPEG_VERSION}-dispergo-${DISPERGO_FFMPEG_RELEASE}" >/dev/null

"$temp_dir/ffmpeg" -hide_banner -buildconf \
  | tr -d "'" > "$temp_dir/buildconf" 2>&1
for flag in \
  --disable-autodetect \
  --disable-everything \
  --disable-network \
  --disable-shared \
  --enable-static \
  --enable-gpl \
  --enable-libopus \
  --enable-libx264 \
  --enable-protocol=pipe \
  --enable-indev=lavfi \
  --enable-demuxer=aac,h264,mpegts,pcm_s16le,rawvideo \
  --enable-muxer=mpegts,opus,rawvideo \
  --enable-decoder=aac,aac_latm,h264,hevc,mp2,mp3,pcm_s16le,rawvideo,wrapped_avframe \
  --enable-encoder=aac,libopus,libx264,rawvideo \
  --enable-parser=aac,aac_latm,h264,hevc,mpegaudio \
  --enable-filter=aformat,aresample,format,fps,scale,testsrc2,yadif
do
  assert_build_flag "$flag"
done

"$temp_dir/ffmpeg" -hide_banner -protocols > "$temp_dir/protocols" 2>&1
awk 'NF == 1 && $1 != "Input:" && $1 != "Output:" { print $1 }' \
  "$temp_dir/protocols" | sort > "$temp_dir/components"
assert_exact_components protocols "$temp_dir/components" pipe pipe

"$temp_dir/ffmpeg" -hide_banner -encoders > "$temp_dir/list" 2>&1
awk 'length($1) == 6 && $1 ~ /^[VAS]/ && $2 != "=" { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components encoders "$temp_dir/components" aac libopus libx264 rawvideo

"$temp_dir/ffmpeg" -hide_banner -decoders > "$temp_dir/list" 2>&1
awk 'length($1) == 6 && $1 ~ /^[VAS]/ && $2 != "=" { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components decoders "$temp_dir/components" \
  aac aac_latm h264 hevc mp2 mp3 pcm_s16le rawvideo wrapped_avframe

"$temp_dir/ffmpeg" -hide_banner -demuxers > "$temp_dir/list" 2>&1
awk '$1 == "D" { if ($2 == "d") print $3; else print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components demuxers "$temp_dir/components" \
  aac h264 lavfi mpegts rawvideo s16le

"$temp_dir/ffmpeg" -hide_banner -muxers > "$temp_dir/list" 2>&1
awk '$1 == "E" { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components muxers "$temp_dir/components" \
  adts latm mpegts ogg opus rawvideo

"$temp_dir/ffmpeg" -hide_banner -bsfs > "$temp_dir/list" 2>&1
awk 'NF == 1 { print $1 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components bitstream-filters "$temp_dir/components" \
  aac_adtstoasc h264_mp4toannexb hevc_mp4toannexb sink source vvc_mp4toannexb

"$temp_dir/ffmpeg" -hide_banner -filters > "$temp_dir/list" 2>&1
awk 'length($1) == 2 { print $2 }' "$temp_dir/list" \
  | sort > "$temp_dir/components"
assert_exact_components filters "$temp_dir/components" \
  abuffer abuffersink aformat alphamerge anull aresample atrim buffer buffersink crop \
  format fps hflip null rotate scale testsrc2 transpose trim vflip yadif

# Exercise the packaged encoder, muxer, demuxer and decoder over pipes.
"$temp_dir/ffmpeg" -hide_banner -loglevel error -nostdin \
  -f lavfi -i testsrc2=size=128x72:rate=30 -t 0.3 \
  -vf scale=64:36,yadif -c:v libx264 -f mpegts pipe:1 > "$temp_dir/video.ts"
"$temp_dir/ffmpeg" -hide_banner -loglevel error -nostdin \
  -f mpegts -i pipe:0 -frames:v 1 -pix_fmt rgb24 -f rawvideo pipe:1 \
  < "$temp_dir/video.ts" > "$temp_dir/frame.rgb"
[ "$(wc -c < "$temp_dir/frame.rgb")" -eq 6912 ]

dd if=/dev/zero bs=960 count=4 2>/dev/null | \
  "$temp_dir/ffmpeg" -hide_banner -loglevel error -nostdin \
    -f s16le -ar 48000 -ac 1 -i pipe:0 -c:a libopus -f opus pipe:1 \
    > "$temp_dir/audio.opus"
grep -aFq OpusHead "$temp_dir/audio.opus"
