#!/usr/bin/env bash
# Install the pinned bws (Bitwarden Secrets Manager CLI) release into ~/.local/bin. Safe to re-run.
#   --check   exit 0 if a bws is already on PATH
#   --remove  delete the bws this script installed (never one you installed yourself)
set -u
VERSION=2.1.0
BIN="$HOME/.local/bin"; MARK="$BIN/.bws-claude-kit"

case "${1:-}" in
  --check) command -v bws >/dev/null; exit ;;
  --remove) [ -f "$MARK" ] && rm -f "$BIN/bws" "$MARK"; exit 0 ;;
esac

command -v bws >/dev/null && { echo "bws is already installed"; exit 0; }
# sha256 of the official zips for $VERSION (bws-sha256-checksums-$VERSION.txt on the release). Bump both with VERSION.
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) arch=aarch64 sha=9cb1c1c6e6164d83b2e339883ba02b4cbb37188ce9a484b1ce8249443163e066 ;;
  Darwin-x86_64) arch=x86_64 sha=6f626b3971368902af1b9847c02791a1b4666969d7561e2047681cded7997537 ;;
  *) echo "bws: no pinned download for $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac
sha=${BWS_SHA256:-$sha} # tests only

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
echo "Downloading bws $VERSION..."
curl -fsSL "https://github.com/bitwarden/sdk-sm/releases/download/bws-v$VERSION/bws-$arch-apple-darwin-$VERSION.zip" -o "$tmp/bws.zip" \
  || { echo "bws: download failed" >&2; exit 1; }
got=$(shasum -a 256 "$tmp/bws.zip" | awk '{print $1}')
[ "$got" = "$sha" ] || { echo "bws: checksum mismatch (expected $sha, got $got): not installed" >&2; exit 1; }
unzip -q -o "$tmp/bws.zip" bws -d "$tmp" || { echo "bws: could not unpack the download" >&2; exit 1; }
mkdir -p "$BIN" && install -m 755 "$tmp/bws" "$BIN/bws" && printf '%s\n' "$VERSION" >"$MARK"
