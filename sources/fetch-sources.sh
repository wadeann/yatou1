#!/usr/bin/env bash
# Fetch source snapshots used by agent/research/*.
# Usage: bash sources/fetch-sources.sh [--with-leak]
# Pinned to the commits recorded in sources/README.md; tarballs have no git history.
set -euo pipefail

cd "$(dirname "$0")"

with_leak=0
[[ "${1:-}" == "--with-leak" ]] && with_leak=1

fetch() { # name url
  local name=$1 url=$2
  echo "==> $name"
  rm -rf "$name" "$name.tar.gz"
  curl -fsSL --retry 2 -o "$name.tar.gz" "$url"
  mkdir -p "$name"
  tar -xzf "$name.tar.gz" -C "$name" --strip-components=1
  rm -f "$name.tar.gz"
}

fetch codex    "https://codeload.github.com/openai/codex/tar.gz/refs/heads/main"
fetch opencode "https://codeload.github.com/anomalyco/opencode/tar.gz/refs/heads/dev"
fetch oh-my-pi "https://codeload.github.com/can1357/oh-my-pi/tar.gz/refs/heads/main"
fetch claude-code "https://codeload.github.com/anthropics/claude-code/tar.gz/refs/heads/main"

if [[ $with_leak -eq 1 ]]; then
  echo "WARNING: claude-code-leak is unpublished, unlicensed proprietary source."
  echo "         Research use only; do not redistribute."
  fetch claude-code-leak "https://codeload.github.com/Hyper66666/claude-code-sourcemap/tar.gz/refs/heads/main"
else
  echo "Skipping claude-code-leak (pass --with-leak to fetch it)."
fi
