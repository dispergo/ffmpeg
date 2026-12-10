# syntax=docker/dockerfile:1@sha256:ecfaec9ed6d810b56388c508f4121597bfbba70d41a6dfeee4d8cad5f295fc32

# The builder image and every explicitly installed package are pinned. Source
# pins and checksums live in versions.env so one reviewed file owns each FFmpeg
# release update.
FROM alpine:3.23.8@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2 AS build

COPY apk-packages.lock /build/apk-packages.lock
RUN xargs apk add --no-cache < /build/apk-packages.lock

COPY versions.env /build/versions.env

RUN set -eux; \
    . /build/versions.env; \
    export SOURCE_DATE_EPOCH; \
    mkdir -p /src /opt/x264 /out/licenses/x264; \
    curl --fail --silent --show-error --location \
      --output /src/x264.tar.bz2 \
      "https://code.videolan.org/videolan/x264/-/archive/${X264_REVISION}/x264-${X264_REVISION}.tar.bz2"; \
    printf '%s  %s\n' "${X264_SHA256}" /src/x264.tar.bz2 | sha256sum -c -; \
    tar -xf /src/x264.tar.bz2 -C /src; \
    cd "/src/x264-${X264_REVISION}"; \
    ./configure \
      --prefix=/opt/x264 \
      --enable-static \
      --enable-pic \
      --disable-cli \
      --disable-opencl \
      --bit-depth=8; \
    make -j"$(getconf _NPROCESSORS_ONLN)"; \
    make install; \
    cp COPYING /out/licenses/x264/COPYING

RUN set -eux; \
    . /build/versions.env; \
    export SOURCE_DATE_EPOCH; \
    mkdir -p /opt/opus /out/licenses/opus; \
    curl --fail --silent --show-error --location \
      --output /src/opus.tar.gz \
      "https://downloads.xiph.org/releases/opus/opus-${OPUS_VERSION}.tar.gz"; \
    printf '%s  %s\n' "${OPUS_SHA256}" /src/opus.tar.gz | sha256sum -c -; \
    tar -xf /src/opus.tar.gz -C /src; \
    cd "/src/opus-${OPUS_VERSION}"; \
    ./configure \
      --prefix=/opt/opus \
      --disable-shared \
      --enable-static \
      --disable-dependency-tracking \
      --disable-doc \
      --disable-extra-programs \
      --disable-qext \
      --disable-custom-modes \
      --disable-opus-custom-api \
      --disable-dred \
      --disable-deep-plc \
      --disable-osce \
      --disable-osce-training-data \
      --disable-lossgen; \
    make -j"$(getconf _NPROCESSORS_ONLN)"; \
    make install; \
    cp COPYING /out/licenses/opus/COPYING

ARG REVISION=unknown
ARG FFMPEG_FILTERS=aformat,aresample,format,fps,scale,testsrc2,yadif

RUN set -eux; \
    . /build/versions.env; \
    export SOURCE_DATE_EPOCH; \
    mkdir -p /out/licenses/ffmpeg; \
    curl --fail --silent --show-error --location \
      --output /src/ffmpeg.tar.xz \
      "https://ffmpeg.org/releases/ffmpeg-${FFMPEG_VERSION}.tar.xz"; \
    printf '%s  %s\n' "${FFMPEG_SHA256}" /src/ffmpeg.tar.xz | sha256sum -c -; \
    tar -xf /src/ffmpeg.tar.xz -C /src; \
    cd "/src/ffmpeg-${FFMPEG_VERSION}"; \
    PKG_CONFIG_PATH=/opt/x264/lib/pkgconfig:/opt/opus/lib/pkgconfig \
    ./configure \
      --prefix=/opt/ffmpeg \
      --extra-version=dispergo-${DISPERGO_FFMPEG_RELEASE} \
      --pkg-config-flags=--static \
      --extra-cflags='-I/opt/x264/include -I/opt/opus/include' \
      --extra-ldflags='-L/opt/x264/lib -L/opt/opus/lib -static' \
      --extra-libs='-lpthread -lm' \
      --disable-autodetect \
      --disable-debug \
      --disable-doc \
      --disable-everything \
      --disable-network \
      --disable-shared \
      --enable-static \
      --enable-ffmpeg \
      --disable-ffplay \
      --disable-ffprobe \
      --enable-gpl \
      --enable-libopus \
      --enable-libx264 \
      --enable-avcodec \
      --enable-avdevice \
      --enable-avfilter \
      --enable-avformat \
      --enable-swresample \
      --enable-swscale \
      --enable-protocol=pipe \
      --enable-indev=lavfi \
      --enable-demuxer=aac,h264,mpegts,pcm_s16le,rawvideo \
      --enable-muxer=mpegts,opus,rawvideo \
      --enable-decoder=aac,aac_latm,h264,hevc,mp2,mp3,pcm_s16le,rawvideo,wrapped_avframe \
      --enable-encoder=aac,libopus,libx264,rawvideo \
      --enable-parser=aac,aac_latm,h264,hevc,mpegaudio \
      --enable-filter=${FFMPEG_FILTERS} \
      || { tail -n 200 ffbuild/config.log; exit 1; }; \
    make -j"$(getconf _NPROCESSORS_ONLN)" ffmpeg; \
    cp ffmpeg /out/ffmpeg; \
    strip /out/ffmpeg; \
    cp COPYING.GPLv2 LICENSE.md /out/licenses/ffmpeg/; \
    file /out/ffmpeg | grep -Eq 'statically linked|static-pie linked'; \
    { \
      printf 'dispergo-ffmpeg-release=%s\n' "${DISPERGO_FFMPEG_RELEASE}"; \
      printf 'ffmpeg-version=%s\n' "${FFMPEG_VERSION}"; \
      printf 'ffmpeg-sha256=%s\n' "${FFMPEG_SHA256}"; \
      printf 'x264-revision=%s\n' "${X264_REVISION}"; \
      printf 'x264-sha256=%s\n' "${X264_SHA256}"; \
      printf 'opus-version=%s\n' "${OPUS_VERSION}"; \
      printf 'opus-sha256=%s\n' "${OPUS_SHA256}"; \
      printf 'apk-packages-sha256=%s\n' "$(sha256sum /build/apk-packages.lock | cut -d ' ' -f 1)"; \
      printf 'source-date-epoch=%s\n' "${SOURCE_DATE_EPOCH}"; \
      printf 'repository-revision=%s\n' "${REVISION}"; \
      /out/ffmpeg -hide_banner -version; \
    } > /out/build-info.txt

FROM scratch AS release

ARG VERSION=unknown
ARG REVISION=unknown

COPY --from=build /out/ffmpeg /ffmpeg
COPY --from=build /out/build-info.txt /build-info.txt
COPY --from=build /out/licenses /licenses

LABEL org.opencontainers.image.source="https://github.com/dispergo/ffmpeg" \
      org.opencontainers.image.description="Minimal static FFmpeg for Dispergo media worker paths" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.licenses="GPL-2.0-or-later"

ENTRYPOINT ["/ffmpeg"]
