#!/bin/sh

# Build Alicorn's wgpu-native distribution on Linux or macOS from pinned source.
# Mirrors tools/build_wgpu_native.ps1:
#   upstream v29.0.1.1 (6aed50955d934ac36049ba8d002034841633ae02)
#   + upstream PR #650 (src/lib.rs at f5a76d821b19a01298cb65108b0c3e4f8d4b7aa0)
#   + optionally upstream PR #619 memory hints (--memory-hints)
#
# Requires: git, rustup with the pinned toolchain, a C linker, libclang
# (set LIBCLANG_PATH or --llvm-dir), and Python 3.

set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
. "$root/tools/wgpu_native_macos.sh"
dist_root="$root/out/wgpu-native-dist"
source_dir="$dist_root/src"
output_dir="$dist_root/package"
memory_hints=0
reproducible=0
target=''
llvm_dir=''

while [ "$#" -gt 0 ]; do
	case "$1" in
		--output-dir) [ "$#" -ge 2 ] || { echo '--output-dir needs a value' >&2; exit 2; }; output_dir=$2; shift 2 ;;
		--memory-hints) memory_hints=1; shift ;;
		--reproducible) reproducible=1; shift ;;
		--target) [ "$#" -ge 2 ] || { echo '--target needs a value' >&2; exit 2; }; target=$2; shift 2 ;;
		--llvm-dir) [ "$#" -ge 2 ] || { echo '--llvm-dir needs a value' >&2; exit 2; }; llvm_dir=$2; shift 2 ;;
		*) echo "Unknown argument: $1" >&2; exit 2 ;;
	esac
done

case "$output_dir" in
	/*) ;;
	*) output_dir="$root/$output_dir" ;;
esac

if [ -z "$target" ]; then
	case "$(uname -s):$(uname -m)" in
		Linux:x86_64) target=x86_64-unknown-linux-gnu ;;
		Linux:aarch64|Linux:arm64) target=aarch64-unknown-linux-gnu ;;
		Darwin:arm64) target=aarch64-apple-darwin ;;
		Darwin:x86_64) target=x86_64-apple-darwin ;;
		*) echo "Unsupported host $(uname -s) $(uname -m); pass --target." >&2; exit 1 ;;
	esac
fi

upstream_repository='https://github.com/gfx-rs/wgpu-native.git'
upstream_tag='v29.0.1.1'
upstream_commit='6aed50955d934ac36049ba8d002034841633ae02'
patch650_name='wgpu-native-v29.0.1.1-upstream-650.patch'
patch650_sha='F35A15407FB7CBE8AA405E536DAE3AE1EFE7C0411BC51DEF742BEB76BDF18CA2'
patch_hints_name='wgpu-native-v29.0.1.1-memory-hints.patch'
patch_hints_sha='EE666A1AA04BFC32D9D640A1ECFD95DC06546686DF8117F6F78289E4A88EE5F7'

for command in git cargo rustc python3; do
	command -v "$command" >/dev/null 2>&1 || {
		if [ "$command" = python3 ] && command -v python >/dev/null 2>&1; then continue; fi
		echo "Required command '$command' was not found on PATH." >&2
		exit 1
	}
done
python=python3
command -v "$python" >/dev/null 2>&1 || python=python

sha256_file() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{print $1}'
	else
		shasum -a 256 "$1" | awk '{print $1}'
	fi
}

assert_sha() {
	actual=$(sha256_file "$1" | tr 'a-f' 'A-F')
	expected=$(printf '%s' "$2" | tr 'a-f' 'A-F')
	if [ "$actual" != "$expected" ]; then
		echo "$3 SHA-256 mismatch. Expected $expected; got $actual ($1)." >&2
		exit 1
	fi
}

toolchain_file="$root/dependencies/wgpu-native/rust-toolchain.toml"
toolchain=$(sed -n 's/^[[:space:]]*channel[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$toolchain_file" | head -n 1)
[ -n "$toolchain" ] || { echo "No channel found in $toolchain_file" >&2; exit 1; }
if ! rustc_version=$(rustc "+$toolchain" --version 2>&1); then
	echo "Rust toolchain $toolchain is not installed. Run: rustup toolchain install $toolchain --profile minimal" >&2
	exit 1
fi

resolve_libclang_dir() {
	candidates=''
	[ -n "$llvm_dir" ] && candidates="$llvm_dir/lib $llvm_dir/bin $candidates"
	[ -n "${LIBCLANG_PATH:-}" ] && candidates="$LIBCLANG_PATH $candidates"
	if command -v llvm-config >/dev/null 2>&1; then
		candidates="$(llvm-config --libdir 2>/dev/null || true) $candidates"
	fi
	if [ "$(uname -s)" = Darwin ] && command -v brew >/dev/null 2>&1; then
		candidates="$(brew --prefix llvm 2>/dev/null || true)/lib $candidates"
	fi
	for pattern in /usr/lib/llvm-*/lib /usr/lib/x86_64-linux-gnu /usr/lib/aarch64-linux-gnu; do
		for candidate in $pattern; do candidates="$candidates $candidate"; done
	done
	for directory in $candidates; do
		[ -d "$directory" ] || continue
		for library in libclang.so libclang.so.1 libclang.so.2 libclang.dylib; do
			if [ -f "$directory/$library" ] || [ -L "$directory/$library" ]; then
				(CDPATH= cd -- "$directory" && pwd -P)
				return 0
			fi
		done
	done
	echo "libclang was not found. Set LIBCLANG_PATH or pass --llvm-dir to a directory containing libclang.so/libclang.dylib." >&2
	echo 'Ubuntu: apt-get install -y llvm-dev libclang-dev clang' >&2
	echo 'macOS: brew install llvm' >&2
	return 1
}

libclang_dir=$(resolve_libclang_dir)
libclang_sha=''
for library in "$libclang_dir"/libclang.so "$libclang_dir"/libclang.so.* "$libclang_dir"/libclang.dylib; do
	if [ -f "$library" ] || [ -L "$library" ]; then
		libclang_sha=$(sha256_file "$library")
		break
	fi
done
[ -n "$libclang_sha" ] || { echo "Could not hash libclang in $libclang_dir." >&2; exit 1; }

# Prepare the pinned upstream source at a stable absolute path.
if [ ! -d "$source_dir/.git" ]; then
	mkdir -p "$source_dir"
	git -C "$source_dir" init --quiet
	git -C "$source_dir" remote add origin "$upstream_repository"
else
	git -C "$source_dir" remote set-url origin "$upstream_repository"
fi
tag_commit=$(git -C "$source_dir" rev-parse --verify --quiet "refs/tags/$upstream_tag^{commit}" 2>/dev/null || true)
if [ "$tag_commit" != "$upstream_commit" ]; then
	git -C "$source_dir" fetch --quiet --tags --force origin
fi
git -C "$source_dir" -c advice.detachedHead=false checkout --quiet --force --detach "$upstream_commit"
git -C "$source_dir" reset --quiet --hard "$upstream_commit"
git -C "$source_dir" clean -ffdxq
git -C "$source_dir" submodule sync --quiet
git -C "$source_dir" submodule update --init --recursive --force --quiet
head=$(git -C "$source_dir" rev-parse HEAD)
[ "$head" = "$upstream_commit" ] || { echo "Upstream checkout is $head, expected $upstream_commit." >&2; exit 1; }

patch_dir="$root/dependencies/patches"
assert_sha "$patch_dir/$patch650_name" "$patch650_sha" "$patch650_name"
git -C "$source_dir" apply --check "$patch_dir/$patch650_name"
git -C "$source_dir" apply "$patch_dir/$patch650_name"
applied_patches="$patch650_name=$patch650_sha"
if [ "$memory_hints" = 1 ]; then
	assert_sha "$patch_dir/$patch_hints_name" "$patch_hints_sha" "$patch_hints_name"
	git -C "$source_dir" apply --check "$patch_dir/$patch_hints_name"
	git -C "$source_dir" apply "$patch_dir/$patch_hints_name"
	applied_patches="$applied_patches $patch_hints_name=$patch_hints_sha"
fi

variant=650
[ "$memory_hints" = 1 ] && variant=650-memory-hints
target_dir="$dist_root/target-$variant-$target"

case "$target" in
	*linux*) shared_name=libwgpu_native.so; support_names='libwgpu_native.a' ;;
	*apple*) shared_name=libwgpu_native.dylib; support_names='libwgpu_native.a' ;;
	*windows*) shared_name=wgpu_native.dll; support_names='wgpu_native.dll.lib wgpu_native.lib' ;;
	*) echo "Unsupported target '$target'." >&2; exit 1 ;;
esac

invoke_cargo_build() {
	if [ "${1:-}" = clean ]; then rm -rf "$target_dir"; fi
	case "$target" in
		*windows-msvc*)
			LIBCLANG_PATH="$libclang_dir" WGPU_NATIVE_VERSION="$upstream_tag" CARGO_TARGET_DIR="$target_dir" \
				cargo "+$toolchain" rustc --manifest-path "$source_dir/Cargo.toml" --release --locked \
				--target "$target" --lib -- -C link-arg=/Brepro
			;;
		*)
			LIBCLANG_PATH="$libclang_dir" WGPU_NATIVE_VERSION="$upstream_tag" CARGO_TARGET_DIR="$target_dir" \
				cargo "+$toolchain" build --manifest-path "$source_dir/Cargo.toml" --release --locked --target "$target"
			;;
	esac
	release_dir="$target_dir/$target/release"
	[ -f "$release_dir/$shared_name" ] || { echo "Cargo did not produce $shared_name in $release_dir." >&2; return 1; }
	case "$target" in
		*apple*)
			# Cargo records the absolute build-tree path as LC_ID_DYLIB. Rewrite
			# it to the relocatable @rpath install name and audit the dylib
			# before it can be published or pinned.
			alicorn_wgpu_macos_dylib_normalize "$release_dir/$shared_name" "$dist_root"
			;;
	esac
}
if [ "$reproducible" = 1 ]; then invoke_cargo_build clean; else invoke_cargo_build; fi
first_sha=$(sha256_file "$release_dir/$shared_name" | tr 'a-f' 'A-F')

reproducibility=not-run
if [ "$reproducible" = 1 ]; then
	invoke_cargo_build clean
	second_sha=$(sha256_file "$release_dir/$shared_name" | tr 'a-f' 'A-F')
	if [ "$first_sha" != "$second_sha" ]; then
		echo "wgpu-native $shared_name is not reproducible: $first_sha then $second_sha." >&2
		exit 1
	fi
	reproducibility=verified
	echo "Reproducible: two clean builds produced $first_sha"
fi

rm -rf "$output_dir"
mkdir -p "$output_dir/lib" "$output_dir/include/webgpu" "$output_dir/licenses" "$output_dir/wgpu-native-meta/patches"
for name in $shared_name $support_names; do
	if [ -f "$release_dir/$name" ]; then
		cp "$release_dir/$name" "$output_dir/lib/$name"
	elif [ "$name" = "$shared_name" ]; then
		echo "Missing shared library $release_dir/$name." >&2
		exit 1
	fi
done
case "$target" in
	*apple*) alicorn_wgpu_macos_dylib_audit "$output_dir/lib/$shared_name" ;;
esac
cp "$source_dir/ffi/wgpu.h" "$output_dir/include/webgpu/wgpu.h"
cp "$source_dir/ffi/webgpu-headers/webgpu.h" "$output_dir/include/webgpu/webgpu.h"
cp "$source_dir/LICENSE.APACHE" "$output_dir/licenses/LICENSE-APACHE.txt"
cp "$source_dir/LICENSE.MIT" "$output_dir/licenses/LICENSE-MIT.txt"
cp "$source_dir/Cargo.lock" "$output_dir/wgpu-native-meta/Cargo.lock"
cp "$patch_dir/$patch650_name" "$output_dir/wgpu-native-meta/patches/$patch650_name"
if [ "$memory_hints" = 1 ]; then
	cp "$patch_dir/$patch_hints_name" "$output_dir/wgpu-native-meta/patches/$patch_hints_name"
fi

if [ "$memory_hints" = 1 ]; then
	"$python" "$root/tools/wgpu_native_notices.py" --source "$source_dir" --out "$output_dir/licenses" \
		--cargo cargo --toolchain "$toolchain" --upstream-commit "$upstream_commit" \
		--patches "$patch650_name" --patches "$patch_hints_name"
else
	"$python" "$root/tools/wgpu_native_notices.py" --source "$source_dir" --out "$output_dir/licenses" \
		--cargo cargo --toolchain "$toolchain" --upstream-commit "$upstream_commit" \
		--patches "$patch650_name"
fi

memory_hints_value=false
[ "$memory_hints" = 1 ] && memory_hints_value=true
set -- "$python" "$root/tools/wgpu_native_package.py" \
	--package "$output_dir" \
	--upstream-repository "$upstream_repository" \
	--upstream-tag "$upstream_tag" \
	--upstream-commit "$upstream_commit" \
	--memory-hints "$memory_hints_value" \
	--target "$target" \
	--rust-toolchain "$toolchain" \
	--rustc-version "$rustc_version" \
	--libclang-sha256 "$libclang_sha" \
	--shared-lib "lib/$shared_name" \
	--reproducibility "$reproducibility"
for patch in $applied_patches; do set -- "$@" --patch "$patch"; done
case "$target" in *windows-msvc*) set -- "$@" --build-flag 'rustc link-arg=/Brepro' ;; esac
if [ "$reproducible" = 1 ]; then set -- "$@" --repro-sha256 "$first_sha"; fi
"$@"

final_sha=$(sha256_file "$output_dir/lib/$shared_name" | tr 'a-f' 'A-F')
echo "Built wgpu-native $upstream_tag ($variant) for $target"
echo "Binary: $output_dir/lib/$shared_name"
echo "SHA-256: $final_sha"
echo "Checksums: $output_dir/SHA256SUMS.txt"

