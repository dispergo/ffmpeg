#!/usr/bin/env bash
set -euo pipefail

[ "$#" -eq 2 ] || { echo "usage: $0 IMAGES_DIRECTORY SOURCE_DIRECTORY" >&2; exit 2; }
image_dir=$1
source_dir=$2
image=ghcr.io/dispergo/ffmpeg
. build/ffmpeg/versions.env
version=$DISPERGO_FFMPEG_RELEASE
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?-r[1-9][0-9]*$ ]]

scripts/source-bundle.sh "$source_dir"
archive="dispergo-ffmpeg-$version-source.tar.gz"

if gh release view "$version" >/dev/null 2>&1; then
  published=$(mktemp -d)
  trap 'rm -rf "$published"' EXIT
  gh release download "$version" --pattern "$archive" --dir "$published"
  cmp "$source_dir/$archive" "$published/$archive"
else
  gh release create "$version" --target "$GITHUB_SHA" --title "FFmpeg $version" \
    --notes "Corresponding source for ghcr.io/dispergo/ffmpeg:$version." \
    "$source_dir/$archive" "$source_dir/$archive.sha256"
fi

registry_token="$(curl -fsS --user "$GITHUB_ACTOR:$GH_TOKEN" \
  'https://ghcr.io/token?service=ghcr.io&scope=repository:dispergo/ffmpeg:pull' | jq -er .token)"
refs=()
for arch in amd64 arm64; do
  local_ref="dispergo-ffmpeg:verify-$arch"
  ref="$image:$version-$arch"
  docker image load -i "$image_dir/$arch.tar"
  config=$(docker image inspect --format '{{.Id}}' "$local_ref")
  [[ "$(docker image inspect --format '{{.Os}}/{{.Architecture}}' "$local_ref")" == "linux/$arch" ]]
  status="$(curl -sS -o /dev/null -w '%{http_code}' --head \
    --header "Authorization: Bearer $registry_token" \
    --header 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://ghcr.io/v2/dispergo/ffmpeg/manifests/$version-$arch")"
  case "$status" in
    200)
      test "$(docker buildx imagetools inspect --raw "$ref" | jq -er .config.digest)" = "$config"
      ;;
    404)
      docker image tag "$local_ref" "$ref"
      docker image push "$ref"
      ;;
    *) echo "GHCR returned HTTP $status for $ref" >&2; exit 1 ;;
  esac
  refs+=("$ref")
done

status="$(curl -sS -o /dev/null -w '%{http_code}' --head \
  --header "Authorization: Bearer $registry_token" \
  --header 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json' \
  "https://ghcr.io/v2/dispergo/ffmpeg/manifests/$version")"
case "$status" in
  200)
    for i in 0 1; do
      arch=amd64
      if [[ "$i" == 1 ]]; then arch=arm64; fi
      expected="$(docker buildx imagetools inspect "${refs[$i]}" --format '{{json .Manifest}}' | jq -er .digest)"
      actual="$(docker buildx imagetools inspect --raw "$image:$version" | jq -er --arg arch "$arch" \
        '.manifests[] | select(.platform.os == "linux" and .platform.architecture == $arch) | .digest')"
      test "$actual" = "$expected"
    done
    ;;
  404)
    docker buildx imagetools create --tag "$image:$version" "${refs[@]}"
    ;;
  *) echo "GHCR returned HTTP $status for $image:$version" >&2; exit 1 ;;
esac
docker buildx imagetools inspect "$image:$version"
