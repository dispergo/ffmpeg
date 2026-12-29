# syntax=docker/dockerfile:1@sha256:ecfaec9ed6d810b56388c508f4121597bfbba70d41a6dfeee4d8cad5f295fc32

FROM --platform=$BUILDPLATFORM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979 AS tools
COPY debian-packages.lock /build/
ARG BUILDARCH
ARG TARGETARCH
RUN set -eu; \
    case "$BUILDARCH/$TARGETARCH" in \
      amd64/amd64|arm64/arm64) set -- ;; \
      amd64/arm64) set -- gcc-aarch64-linux-gnu=4:14.2.0-1 libc6-dev-arm64-cross=2.41-11cross1 ;; \
      *) echo "Unsupported build $BUILDARCH/$TARGETARCH" >&2; exit 1 ;; \
    esac; \
    apt-get update; \
    xargs apt-get install -y --no-install-recommends "$@" < /build/debian-packages.lock

FROM tools AS sources
WORKDIR /src
COPY versions.env sources.sh /build/
RUN set -eu; . /build/versions.env; . /build/sources.sh; media_sources

FROM sources AS build
COPY build.sh /build/
ARG FFMPEG_FILTERS=aformat,aresample,format,fps,hwdownload,scale,testsrc2,yadif
RUN sh /build/build.sh

FROM build AS package
COPY runtime.sh /build/
ARG REVISION=unknown
ARG VERSION=unknown
RUN sh /build/runtime.sh

FROM scratch AS release
ARG VERSION=unknown
ARG REVISION=unknown
COPY --from=package /out/ /
LABEL org.opencontainers.image.source="https://github.com/dispergo/ffmpeg" \
      org.opencontainers.image.description="FFmpeg with CPU codecs and optional NVIDIA acceleration" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.licenses="GPL-2.0-or-later"
ENV NVIDIA_DRIVER_CAPABILITIES=compute,video
ENTRYPOINT ["/ffmpeg"]
