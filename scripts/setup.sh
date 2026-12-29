#!/bin/bash
# Creates upstream/mac: TLOU-Remastered-Mac at a fixed commit with this port's engine patch.
set -euo pipefail
cd "$(dirname "$0")/.."
BASE="${BASE:-https://github.com/Liawyer/TLOU-Remastered-Mac.git}"
COMMIT=7ca6c3f8f9b3e3f2f92578da7537d8371c10f658
if [ -e upstream/mac ]; then
  echo "upstream/mac already exists. Move it away first." >&2; exit 1
fi
mkdir -p upstream
git clone --quiet "$BASE" upstream/mac
git -C upstream/mac checkout --quiet "$COMMIT"
git -C upstream/mac submodule update --quiet --init --recursive
git -C upstream/mac apply "$PWD/patches/engine.patch"
echo "Ready: upstream/mac"
