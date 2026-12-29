#!/bin/bash
# Builds your own app from a dump of your own copy. The result contains compiled
# game code, so keep it for yourself.
set -euo pipefail
app="$(cd "$(dirname "$0")/.." && pwd)"
game="$(cd "${1:?Pass your game directory}" && pwd)"
src="${PS4RECOMP_SOURCE:-$app/../upstream/mac}"
[[ -s "$game/eboot.bin" && -s "$game/sce_sys/param.sfo" && -d "$game/build/ps4/main" ]] || {
  echo "This build requires the full TLOU game folder." >&2
  exit 1
}
[[ -s "$app/runtime/kit/lib/libPS4Recomp.a" && -s "$src/go.mod" ]] || {
  echo "Run scripts/setup.sh and scripts/build-libs.sh first." >&2
  exit 1
}
# The build only fits the base game. Read the title and version from param.sfo.
id="$(python3 "$app/runtime/title.py" "$game/sce_sys/param.sfo")"
mkdir -p "$app/out"
work="$(mktemp -d "$app/out/aot.XXXXXX")"
mkdir "$work/tool"
for d in vendor pkg cmd; do ditto "$src/$d" "$work/tool/$d"; done
cp "$src/go.sum" "$work/tool/"
# The project's vendored dependencies also build with Go 1.26.5 on this Mac.
sed 's/^go 1.27.1$/go 1.26.0/' "$src/go.mod" > "$work/tool/go.mod"
export GOTOOLCHAIN=local GOPROXY=off GOMAXPROCS=6 GOMEMLIMIT=5GiB
cd "$work/tool"
go vet -mod=vendor ./cmd/ps4-recomp ./pkg/cli ./pkg/emitter ./pkg/lifter
go build -mod=vendor -o "$work/ps4-recomp" ./cmd/ps4-recomp
cd "$work"
./ps4-recomp build --compile=false -j 5 -o "$work/generated" "$game"
cd "$app"
TLOU_GUEST_DIR="$work/generated" TLOU_GAME_ID="$id" bash build.sh device
