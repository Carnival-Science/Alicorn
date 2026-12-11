#!/bin/sh
# Replay the frozen evaluator with the same render_overlays callback as ui.run.
set -eu

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
root=$(CDPATH='' cd -- "$here/../../.." && pwd -P)
frozen=$here/../issue-308-independent-trial-2/evaluation
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT HUP INT TERM

for variant in a b; do
	case "$variant" in
		a) source=$here/condition-a/maintained ;;
		b) source=$here/condition-b ;;
	esac
	target=$scratch/$variant
	mkdir "$target"
	cp "$source/"*.odin "$target"
	cp "$frozen/condition_${variant}_adapter.odin" "$target"
	sed 's/on_wake=trial_wake_adapter)/on_wake=trial_wake_adapter, render_overlays=render_overlays)/' \
		"$frozen/independent_acceptance_test.odin" > "$target/independent_acceptance_test.odin"
	printf '\nCueboard condition %s\n' "$variant"
	sh "$root/tools/test.sh" "$target" "$@"
done
