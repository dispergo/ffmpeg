# Dispergo FFmpeg

Minimal static Linux FFmpeg builds for Dispergo. This repository contains the
build recipe, dependency pins, and release workflow. The OCI package is
`ghcr.io/dispergo/ffmpeg`. Each release pairs a versioned image with a
corresponding source archive. The archive includes the exact FFmpeg, x264 and
Opus sources, their checksums, and the recipe and package lock used to build
them. The FFmpeg binary is GPL-2.0-or-later. The upstream archives and the
image carry the applicable licenses.

## Verify locally

From the repository root, build and run the checks on the target architecture:

```sh
. build/ffmpeg/versions.env
docker buildx build --load --target release \
  --build-arg "VERSION=$DISPERGO_FFMPEG_RELEASE" \
  --build-arg "REVISION=$(git rev-parse HEAD)" \
  --tag dispergo-ffmpeg:verify build/ffmpeg
scripts/verify-packaged-ffmpeg.sh dispergo-ffmpeg:verify
scripts/source-bundle.sh dist
```

Set `FFMPEG_VERIFY_PLATFORM=linux/arm64` when running the verifier on Linux ARM64.
`dist/*-source.tar.gz` can be unpacked to inspect the build recipe and upstream
archives. In the unpacked `upstream/` directory, run `sha256sum -c SHA256SUMS`
to verify the sources.

## Update FFmpeg

1. Download the desired stable FFmpeg source and its signature from
   [FFmpeg](https://ffmpeg.org/download.html#releases). Verify the signature
   and record the tarball SHA-256.
2. Update `build/ffmpeg/versions.env` with the upstream version, checksum,
   source timestamp and a new release label, for example `9.1-r1`.
   Increment the `-rN` revision for build or dependency changes against
   the same upstream release. Update and verify dependency pins as needed.
3. Open a PR. The workflow builds and verifies the exact packaged binary
   natively on Linux AMD64 and ARM64. Review any component list change against
   upstream and verify the corresponding source archive.
4. After the change reaches main, run **FFmpeg image** with **publish**
   enabled. The workflow requires a public package with Actions write access
   before publishing. Audit existing package versions before changing its
   visibility. Keep immutable tags and source archives for historical builds.
5. Use the released OCI index digest when configuring a server deployment,
   and run the Dispergo media checks with that packaged binary.

## Use with Dispergo

The Server image can run without FFmpeg. For FFmpeg-backed features, make the
binary from a verified `ghcr.io/dispergo/ffmpeg@sha256:...` image available in
the Server container. For example, on compatible Kubernetes runtimes, mount
the FFmpeg OCI image read-only at `/opt/ffmpeg` and configure
`transcode.ffmpegPath` as `/opt/ffmpeg/ffmpeg`. The binary architecture must
match the node. Older runtimes can supply the binary via a shared volume.
