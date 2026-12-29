#!/bin/bash
# Runs the folder, title and touch checks on the Mac with made-up files.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; O="$ROOT/qa/out"; mkdir -p "$O/fx"; cd "$ROOT/app"
python3 tests/make_fixtures.py "$O/fx"
xcrun clang++ -std=c++20 -fobjc-arc -framework Foundation game_folder.mm game_metadata.mm tests/check.mm -o "$O/folder"
xcrun clang++ -std=c++20 -I. -I"$ROOT/upstream/mac/pkg/runtime/modules/libScePad" touch_input.cpp tests/touch.cpp -o "$O/touch"
mkdir -p "$O/home"; export CFFIXED_USER_HOME="$O/home"
"$O/folder" "$O/fx"; "$O/folder" "$O/fx" next-start; "$O/touch"
[ "$(python3 runtime/title.py "$O/fx/good/sce_sys/param.sfo")" = CUSA00552 ]
if python3 runtime/title.py "$O/fx/updated/sce_sys/param.sfo" 2>/dev/null; then echo "FAIL title"; exit 1; fi
echo "ok   title"
