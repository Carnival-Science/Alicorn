#!/bin/sh
# Checks out the AliKit revision pinned by
# examples/08_control_gallery/dependencies.lock.json into .deps/alicorn-kit.
#
# Only the Control Gallery imports AliKit; the core runtime never needs it. Run
# this once after cloning, and again whenever the lock changes. It is safe to
# re-run: an existing checkout is fetched and moved to the locked revision.
#
#   sh tools/bootstrap_alikit.sh
#
# To build against your own AliKit checkout instead, pass --alikit-root PATH to
# the build scripts or set ALIKIT_ROOT.
set -eu
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd -P)
. "$SCRIPT_DIR/common.sh"

repository=$(alicorn_alikit_lock_field "$REPO_ROOT" repository)
revision=$(alicorn_alikit_lock_field "$REPO_ROOT" revision)
if [ -z "$repository" ] || [ -z "$revision" ]; then
	echo "AliKit lock examples/08_control_gallery/dependencies.lock.json must name a repository and a revision." >&2
	exit 1
fi
destination=$REPO_ROOT/.deps/alicorn-kit

if [ ! -e "$destination/.git" ]; then
	if [ -d "$destination" ] && [ -n "$(ls -A "$destination")" ]; then
		echo "$destination exists but is not a git checkout. Move it aside, or point ALIKIT_ROOT at it to use it as an override." >&2
		exit 1
	fi
	mkdir -p "$destination"
	git -C "$destination" init --quiet
	git -C "$destination" remote add origin "$repository"
fi
# Never discard local work: a checkout with uncommitted changes is left as it
# is. Use it as an override, or discard the changes, then bootstrap again.
changes=$(alicorn_git_working_tree_changes "$destination")
if [ -n "$changes" ]; then
	{
		echo "$destination has uncommitted changes; bootstrap will not overwrite them:"
		printf '%s\n' "$changes" | head -n 5 | sed 's/^/    /'
		echo "Discard them (git -C .deps/alicorn-kit checkout -- . and git -C .deps/alicorn-kit clean -fd),"
		echo "or keep them and set ALIKIT_ROOT to this checkout."
	} >&2
	exit 1
fi
git -C "$destination" fetch --quiet --depth 1 origin "$revision"
git -C "$destination" checkout --quiet --detach "$revision"

actual=$(alicorn_git_head_revision "$destination")
if [ "$actual" != "$revision" ]; then
	echo "AliKit checkout is at ${actual:-unknown} after bootstrap; expected $revision." >&2
	exit 1
fi
echo "AliKit $actual at $destination"
