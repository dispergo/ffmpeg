# Changelog

## [Unreleased]

- Package 9.1-r2 with optional H.264 NVENC and H.264/HEVC NVDEC in the CPU image.
  Install the complete bundle at `/opt/ffmpeg` when supplying it to Server.
  The executable now requires the included glibc runtime.
- Accept raw HEVC for thumbnails and allow GPU frames to return to host memory.
- Include the NVIDIA header notices and Debian glibc sources in the packaging
  and check the GPU path on request with `FFMPEG_VERIFY_GPU=1`.

- Move the standalone FFmpeg build into this repository.
- Update the CPU build to FFmpeg 9.1 and generate corresponding source archives.
