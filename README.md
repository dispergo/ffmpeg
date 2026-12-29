# Dispergo FFmpeg

This repository builds one Linux image per architecture for CPU use and
optional NVIDIA acceleration. The 9.1-r2 package includes FFmpeg 9.1,
libx264, AAC and Opus. It accepts raw HEVC for thumbnails and supports
H.264 NVENC and H.264/HEVC NVDEC. A CPU host
needs no driver. GPU use needs compatible hardware and a host NVIDIA driver
exposed to the container with the compute and video capabilities. The image
does not include a driver. The Server's `gpu` profile selects H.264 NVENC.
Hardware decoding needs an explicit request from the caller.

The image runs `/ffmpeg`. The codecs are statically linked. The executable
uses a private glibc runtime so that it can load the host driver. The image
includes notices under `/licenses` and details in `/build-info.txt` and
`/SOURCE.txt`. Keep the matching corresponding source archive with the image.
It contains the build recipe and the upstream FFmpeg, x264, Opus,
nv-codec-headers and Debian glibc sources and checksums. The FFmpeg
executable is GPL-2.0-or-later.

## Build and check locally

Run from the repository root. This example uses a local development tag.
Use a native builder or cross-compile arm64 on amd64. With a multi-platform
Docker image store and an amd64 builder, add
`--platform linux/amd64,linux/arm64` to the build to load both.

```sh
. build/ffmpeg/versions.env
image="localhost/dispergo/ffmpeg:$DISPERGO_FFMPEG_RELEASE"
docker buildx build --load --target release --provenance=false \
  --build-arg "VERSION=$DISPERGO_FFMPEG_RELEASE" \
  --build-arg "REVISION=$(git rev-parse HEAD)-dirty" \
  --tag "$image" build/ffmpeg
FFMPEG_VERIFY_PLATFORM="linux/$(docker version --format '{{.Server.Arch}}')" \
  scripts/verify-packaged-ffmpeg.sh "$image"
scripts/source-bundle.sh dist
```

The verifier runs CPU recipes without GPU access. Set `FFMPEG_VERIFY_GPU=1`
on a native NVIDIA host with the NVIDIA Container Toolkit to also decode
and re-encode 25 frames and check the result. To test arm64 on amd64 set
`FFMPEG_VERIFY_PLATFORM=linux/arm64` and point `FFMPEG_VERIFY_QEMU` to the
absolute path of a static qemu-aarch64 executable. This covers CPU execution
only. Unpack `dist/*-source.tar.gz` and run `sha256sum -c SHA256SUMS` from
the unpacked `upstream/` directory to verify the sources.

## Use with Dispergo

The optional Server wrapper copies the complete image into `/opt/ffmpeg`.
Use the same layout for other images. When using a separate volume, supply
the entire bundle at that path on an executable mount. The 9.1-r2 loader
and libraries must be in `/opt/ffmpeg/lib`. Copying `/ffmpeg` alone worked
with the static 9.1-r1 package and is insufficient for this build.

```sh
container=$(docker create "$image")
mkdir -p bundle
for path in ffmpeg lib licenses SOURCE.txt build-info.txt; do
  docker cp "$container:/$path" bundle/
done
docker rm "$container"
```

Install the contents of `bundle/` at `/opt/ffmpeg` and set the relevant
FFmpeg paths to `/opt/ffmpeg/ffmpeg`. The node and package architectures
must match. For a released package use a verified
`ghcr.io/dispergo/ffmpeg@sha256:...` reference.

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
