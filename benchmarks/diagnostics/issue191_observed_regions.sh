#!/bin/sh
# Build and run the issue #191/#192 observed-regions benchmark and write a raw
# capture with the machine and revision pinned.
#
#   sh benchmarks/diagnostics/issue191_observed_regions.sh [--odin PATH] [--samples N] [OUTPUT]
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd -P)
. "$REPO_ROOT/tools/common.sh"

ODIN_ARG=
SAMPLES=12
OUTPUT=
while [ "$#" -gt 0 ]; do
	case "$1" in
		--odin) ODIN_ARG=$2; shift 2 ;;
		--samples) SAMPLES=$2; shift 2 ;;
		*) OUTPUT=$1; shift ;;
	esac
done
ODIN=$(alicorn_resolve_odin "$ODIN_ARG")

cd "$REPO_ROOT"
mkdir -p out
if [ -z "$OUTPUT" ]; then
	OUTPUT=$REPO_ROOT/docs/benchmarks/raw/issue-191-192-observed-regions-$(uname -s | tr 'A-Z' 'a-z')-$(uname -m).txt
fi
"$ODIN" build benchmarks/diagnostics/issue191_observed_regions.odin -file -o:speed \
	-collection:alicorn=. -out:out/issue191_observed_regions

{
	echo "# issue #191/#192 observed regions"
	echo "revision: $(git rev-parse HEAD)$(git diff --quiet HEAD -- . 2>/dev/null || echo ' (working tree modified)')"
	echo "odin: $("$ODIN" version)"
	echo "host: $(uname -srm)"
	if [ "$(uname -s)" = Darwin ]; then echo "cpu: $(sysctl -n machdep.cpu.brand_string)"; fi
	echo "samples: $SAMPLES"
	echo
	out/issue191_observed_regions --samples="$SAMPLES" --virtual
} > "$OUTPUT"
echo "wrote $OUTPUT"
