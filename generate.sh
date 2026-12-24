#!/usr/bin/env bash
# Regenerate the spec and .changes files from the latest upstream releases.
# Usage: ./generate.sh [stable] [nightly] [cli]     (default: all)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

UPSTREAM=pingdotgg/t3code
API=https://api.github.com/repos

headers=(-H "Accept: application/vnd.github+json")
if [[ -n "${GITHUB_TOKEN:-}" ]]; then
  headers+=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
fi
api() { curl -fsSL --retry 3 "${headers[@]}" "$API/$1"; }

# upstream_file <tag> <path>
upstream_file() { api "$UPSTREAM/contents/$2?ref=$1" | jq -r .content | base64 -d; }

die() { echo "ERROR: $*" >&2; exit 1; }

# asset_sha256 <release json> <asset name>
asset_sha256() {
  local digest
  digest="$(jq -r --arg n "$2" '.assets[] | select(.name == $n) | .digest // empty' <<<"$1")"
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || die "no sha256 digest for asset $2"
  echo "${digest#sha256:}"
}

generate() {
  local channel="$1" name display="" summary="" note="" release template=template/t3code.spec.in
  case "$channel" in
    stable)
      name=t3code
      display="T3 Code"
      summary="Desktop GUI for local coding agents"
      note=""
      release="$(api "$UPSTREAM/releases/latest")"
      ;;
    nightly)
      name=t3code-nightly
      display="T3 Code Nightly"
      summary="Desktop GUI for local coding agents (nightly builds)"
      note=$'\nNightly channel. Can be installed next to the stable t3code package.\n'
      release="$(api "$UPSTREAM/releases?per_page=50" | jq -e '
        [.[] | select(.draft | not)
             | select(.tag_name | test("^v[0-9.]+-nightly\\."))] | first')" ||
        die "no nightly release found"
      ;;
    cli)
      name=t3code-cli
      template=template/t3code-cli.spec.in
      release="$(api "$UPSTREAM/releases/latest")"
      ;;
    *) die "unknown channel: $channel" ;;
  esac

  local tag upstream_version version electron="" ffmpeg_release sha_cli="" cloudflared_min="" sha_deb="" sha_ffmpeg=""
  tag="$(jq -r .tag_name <<<"$release")"
  # These values end up in a spec file that gets executed: accept known formats only
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-nightly\.[0-9]+\.[0-9]+)?$ ]] || die "unexpected tag: $tag"
  upstream_version="${tag#v}"
  # '~' sorts before the final release: 0.1.18~nightly.X < 0.1.18
  version="${upstream_version/-/\~}"

  local spec="$name/$name.spec" changes="$name/$name.changes"

  if [[ "$channel" == cli ]]; then
    sha_cli="$(asset_sha256 "$release" "t3-$upstream_version-linux-x64.tar.gz")"
    cloudflared_min="$(upstream_file "$tag" packages/shared/src/relayClient.ts |
      sed -n 's/^export const CLOUDFLARED_MIN_VERSION = "\(.*\)";$/\1/p')"
    [[ "$cloudflared_min" =~ ^[0-9]{4}\.[0-9]+\.[0-9]+$ ]] ||
      die "unexpected minimum cloudflared version: $cloudflared_min"
  else
    electron="$(upstream_file "$tag" apps/desktop/package.json |
      jq -r '.dependencies.electron // .devDependencies.electron')"
    [[ "$electron" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "unexpected Electron version: $electron"
    ffmpeg_release="$(api "electron/electron/releases/tags/v$electron")"

    sha_deb="$(asset_sha256 "$release" "T3-Code-$upstream_version-amd64.deb")"
    sha_ffmpeg="$(asset_sha256 "$ffmpeg_release" "ffmpeg-v$electron-linux-x64.zip")"
  fi

  local out old=""
  out="$(<"$template")"
  out="${out//@NAME@/"$name"}"
  out="${out//@DISPLAY_NAME@/"$display"}"
  out="${out//@SUMMARY@/"$summary"}"
  out="${out//@CHANNEL_NOTE@/"$note"}"
  out="${out//@TAG@/"$tag"}"
  out="${out//@UPSTREAM_VERSION@/"$upstream_version"}"
  out="${out//@VERSION@/"$version"}"
  out="${out//@ELECTRON_VERSION@/"$electron"}"
  out="${out//@SHA256_CLI@/"$sha_cli"}"
  out="${out//@CLOUDFLARED_MIN@/"$cloudflared_min"}"
  out="${out//@SHA256_DEB@/"$sha_deb"}"
  out="${out//@SHA256_FFMPEG@/"$sha_ffmpeg"}"

  mkdir -p "$name"
  [[ -f "$spec" ]] && old="$(awk '$1 == "Version:" {print $2; exit}' "$spec")"
  printf '%s\n' "$out" > "$spec"

  if [[ "$old" == "$version" ]]; then
    echo "$name: $version (no new release)"
    return
  fi
  {
    echo "-------------------------------------------------------------------"
    echo "$(LC_ALL=C date -u '+%a %b %e %H:%M:%S UTC %Y') - T3 Code OBS automation <noreply@github.com>"
    echo
    echo "- Update to $version${electron:+ (Electron $electron)}"
    echo "  * https://github.com/$UPSTREAM/releases/tag/$tag"
    echo
    # Nightlies arrive daily: keep the 30 latest entries (6 lines each)
    if [[ -f "$changes" ]]; then head -n 174 "$changes"; fi
  } > "$changes.new"
  mv "$changes.new" "$changes"
  echo "$name: ${old:-none} -> $version"
}

[[ $# -gt 0 ]] || set -- stable nightly cli
for channel in "$@"; do generate "$channel"; done
