#!/bin/sh
# macOS counterpart of tools/wx_reference.ps1. Builds tools/wx_reference/main.cpp
# against the given wxWidgets and captures every `.scene` in a directory the way
# Audacity draws sample markers on macOS (see main.cpp).
#
#   tools/wx_reference.sh --wx-config PATH [--wx-prefix PATH] [--rpath DIR]...
#       SCENE_DIR [OUT_DIR]
#
# Audacity's own wxWidgets is the Conan package in an Acetate/Audacity build:
#   --wx-config <package>/bin/wx-config --wx-prefix <package>
# plus one --rpath for each dependency package its dylibs load (zlib, expat, ...).
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
usage() { echo "Usage: $0 --wx-config PATH [--wx-prefix PATH] [--rpath DIR]... SCENE_DIR [OUT_DIR]" >&2; exit 2; }
WX_CONFIG=
WX_PREFIX=
RPATH_FLAGS=
while [ "$#" -gt 0 ]; do
    case $1 in
        --wx-config) [ "$#" -ge 2 ] || usage; WX_CONFIG=$2; shift 2 ;;
        --wx-prefix) [ "$#" -ge 2 ] || usage; WX_PREFIX=$2; shift 2 ;;
        --rpath) [ "$#" -ge 2 ] || usage; RPATH_FLAGS="$RPATH_FLAGS -Wl,-rpath,$2"; shift 2 ;;
        -*) usage ;;
        *) break ;;
    esac
done
[ -n "$WX_CONFIG" ] && [ "$#" -ge 1 ] || usage
SCENES=$1
OUT_DIR=${2:-$REPO_ROOT/out/wx-reference}
mkdir -p "$OUT_DIR"

WX_FLAGS=$("$WX_CONFIG" ${WX_PREFIX:+--prefix="$WX_PREFIX"} --cxxflags --libs core,base)
# shellcheck disable=SC2086 # wx-config emits a word list.
${CXX:-clang++} -O2 -std=c++17 "$SCRIPT_DIR/wx_reference/main.cpp" $WX_FLAGS \
    ${WX_PREFIX:+-Wl,-rpath,"$WX_PREFIX/lib"} $RPATH_FLAGS -o "$OUT_DIR/wx_reference"

: > "$OUT_DIR/wx-cost.txt"
count=0
for scene in "$SCENES"/*.scene; do
    [ -f "$scene" ] || { echo "No .scene files in '$SCENES'." >&2; exit 1; }
    name=$(basename "$scene" .scene)
    "$OUT_DIR/wx_reference" "--scene=$scene" "--out=$OUT_DIR/$name" \
        --logical-coordinates --outline --no-antialias >> "$OUT_DIR/wx-cost.txt"
    count=$((count + 1))
done
echo "wx-reference: $count scenes captured in $OUT_DIR"
