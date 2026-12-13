#!/usr/bin/env bash
# Install the pinned bws (Bitwarden Secrets Manager CLI) release into ~/.local/bin. Safe to re-run.
#   --check   exit 0 if a bws is already on PATH
#   --remove  delete the bws this script installed (never one you installed yourself)
set -u
VERSION=2.1.0
BIN="$HOME/.local/bin"; MARK="$BIN/.bws-claude-kit"

have() { command -v bws >/dev/null || [ -x "$BIN/bws" ]; }
digest() { shasum -a 256 "$1" | awk '{print $1}'; }

case "${1:-}" in
  --check) have; exit ;;
  # The marker holds the sha256 of what we installed: a bws you swapped in since is not ours to delete.
  --remove)
    [ -f "$MARK" ] || exit 0
    [ "$(cat "$MARK" 2>/dev/null)" = "$VERSION $(digest "$BIN/bws" 2>/dev/null)" ] && rm -f "$BIN/bws"
    rm -f "$MARK"; exit 0 ;;
esac

have && { echo "bws is already installed"; exit 0; }
# sha256 of the official zips for $VERSION (bws-sha256-checksums-$VERSION.txt on the release). Bump both with VERSION.
case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) arch=aarch64 sha=9cb1c1c6e6164d83b2e339883ba02b4cbb37188ce9a484b1ce8249443163e066 ;;
  Darwin-x86_64) arch=x86_64 sha=6f626b3971368902af1b9847c02791a1b4666969d7561e2047681cded7997537 ;;
  *) echo "bws: no pinned download for $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac
sha=${CLAUDE_KIT_TEST_BWS_SHA256:-$sha}

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
echo "Downloading bws $VERSION..."
curl -fsSL "https://github.com/bitwarden/sdk-sm/releases/download/bws-v$VERSION/bws-$arch-apple-darwin-$VERSION.zip" -o "$tmp/bws.zip" \
  || { echo "bws: download failed" >&2; exit 1; }
got=$(digest "$tmp/bws.zip")
[ "$got" = "$sha" ] || { echo "bws: checksum mismatch (expected $sha, got $got): not installed" >&2; exit 1; }
unzip -q -o "$tmp/bws.zip" bws -d "$tmp" || { echo "bws: could not unpack the download" >&2; exit 1; }
mkdir -p "$BIN" && install -m 755 "$tmp/bws" "$BIN/bws" && printf '%s %s\n' "$VERSION" "$(digest "$BIN/bws")" >"$MARK"
