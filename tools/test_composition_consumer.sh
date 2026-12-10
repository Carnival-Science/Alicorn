#!/bin/sh
# Issue #303 out-of-repository consumer check (see test_composition_consumer.ps1).
# Copies tests/fixtures/composition_consumer outside the repository, rejects
# non-public imports, private Runtime reads and keyed regions, then builds and
# tests it against Alicorn's public collections.
#
#   tools/test_composition_consumer.sh [--odin PATH]

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"

ODIN_ARG=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin)
			if [ "$#" -lt 2 ]; then echo "Usage: $0 [--odin PATH]" >&2; exit 2; fi
			ODIN_ARG=$2
			shift 2
			;;
		*) echo "Usage: $0 [--odin PATH]" >&2; exit 2 ;;
	esac
done
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")
FIXTURE=$REPO_ROOT/tests/fixtures/composition_consumer

for source in "$FIXTURE"/*.odin; do
	name=$(basename "$source")
	# Imports must be core/base/vendor or the three public Alicorn packages.
	bad_import=$(sed -n 's/^[[:space:]]*import[[:space:]]\{1,\}\([A-Za-z_][A-Za-z_0-9]*[[:space:]]\{1,\}\)\{0,1\}"\([^"]*\)".*/\2/p' "$source" |
		grep -v -E '^(core|base|vendor):|^alicorn:(runtime|ui|testui)$' || true)
	if [ -n "$bad_import" ]; then
		echo "$name imports '$bad_import'; the consumer fixture may import only alicorn:runtime, alicorn:ui and alicorn:testui." >&2
		exit 1
	fi
	if grep -E -q '\b(rt|runtime|ctx\.runtime|handle\.runtime)\.(pending|nodes|stack|identity_stack|order|frame_open|style_environment|viewport|stats|text_engine|display|focused|invalidated)\b' "$source"; then
		echo "$name reads private Runtime state." >&2
		exit 1
	fi
	if grep -E -q '\b(ui|alicorn)\.[A-Za-z_0-9]*region[A-Za-z_0-9]*' "$source"; then
		echo "$name uses a keyed region; the consumer fixture must compose with ordinary description only." >&2
		exit 1
	fi
done

WORK=$(mktemp -d "${TMPDIR:-/tmp}/alicorn-composition-consumer.XXXXXX")
trap 'rm -rf "$WORK"' EXIT INT TERM
cp -R "$FIXTURE" "$WORK/consumer"
ACCESSKIT_LINK_FLAGS=$(alicorn_accesskit_linker_flags)
alicorn_odin_with_linker_flags "$ODIN" "$ACCESSKIT_LINK_FLAGS" \
	test "$WORK/consumer" "-collection:alicorn=$REPO_ROOT" "-out:$WORK/consumer_tests"
