#!/usr/bin/env bash
# Build the patched libuam.a + uam.h into a SELF-CONTAINED prefix dir.
#
# We build the goose-fixes branch of our uam fork (RSDuck's library support +
# our Maxwell dual-issue and FB_WPOS_Y_TRANSFORM fixes). Both build paths use
# THIS script so they produce an identical libuam:
#   - host  (update-build.sh -> make switch-uam): PREFIX defaults to .cache/switch-uam
#   - docker (Dockerfile.switch): PREFIX is a fixed container dir
# Makefile.libnx is then pointed at $PREFIX via a LIBDIRS prepend, so the patched
# libuam/uam.h win over the toolchain's copies. IMPORTANT: this NEVER writes into
# $DEVKITPRO — the system/container devkitPro install is left untouched.
#

set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
: "${DEVKITPRO:=/opt/devkitpro}"
export DEVKITPRO
# Keep UAM_COMMIT in sync with ARG UAM_COMMIT in Dockerfile.switch.
UAM_COMMIT="${UAM_COMMIT:-f92e27e1c991250143d736cf1b6920228b08d735}"
UAM_REPO="${UAM_REPO:-https://github.com/HueponiK/uam.git}"
# Self-contained install prefix (lib/ + include/). Override via PREFIX env.
PREFIX="${PREFIX:-$HERE/.cache/switch-uam}"
WORK="$HERE/.cache/uam-host"
AR="$DEVKITPRO/devkitA64/bin/aarch64-none-elf-ar"

echo "==> Building patched libuam (pin ${UAM_COMMIT:0:10}) -> $PREFIX"

# 1. Clean clone at the pinned commit. Dev override: UAM_LOCAL=<path> builds
#    that checkout's HEAD + uncommitted (tracked) changes instead of the pin.
if [ ! -d "$WORK/.git" ]; then
	rm -rf "$WORK"
	git clone "$UAM_REPO" "$WORK"
fi
if [ -n "${UAM_LOCAL:-}" ]; then
	echo "==> WARNING: DEV BUILD — libuam from local checkout $UAM_LOCAL (HEAD + dirty), NOT the pin"
	git -C "$WORK" fetch -q "$UAM_LOCAL" HEAD
	git -C "$WORK" checkout -qf FETCH_HEAD
	git -C "$WORK" clean -fdq -e build
	if ! git -C "$UAM_LOCAL" diff --quiet HEAD; then
		git -C "$UAM_LOCAL" diff HEAD | git -C "$WORK" apply
		echo "    overlaid dirty changes from $UAM_LOCAL"
	fi
	if [ ! -f "$WORK/crossfile" ]; then
		echo "ERROR: UAM_LOCAL checkout lacks the library-build support (no crossfile)." >&2
		echo "       Base your dev branch on goose-fixes, not on a devkitPro/master PR branch." >&2
		exit 1
	fi
else
	git -C "$WORK" remote set-url origin "$UAM_REPO"
	git -C "$WORK" fetch -q origin 2>/dev/null || true
	git -C "$WORK" checkout -qf "$UAM_COMMIT"
	git -C "$WORK" reset --hard -q "$UAM_COMMIT"
	git -C "$WORK" clean -fdq -e build
fi

# 2. Cross-build as a static library. The pinned commit references the
#    build_as_library option but doesn't declare it; declare it here.
cd "$WORK"
echo "option('build_as_library', type: 'boolean', value: false, description: 'Build uam as a static library instead of an executable')" > meson_options.txt
rm -rf build
meson setup build --cross-file crossfile --buildtype=release \
	-Dbuild_as_library=true \
	-Dcpp_args=-fno-omit-frame-pointer -Dc_args=-fno-omit-frame-pointer
ninja -C build
test -f build/libuam.a

# 3. __uam_ symbol redirect (avoid collision with RA's bundled mesa GLSL),
#    install into the prefix lib dir.
mkdir -p "$PREFIX/lib" "$PREFIX/include"
cd build
"$AR" -t libuam.a > members.txt
rm -f libuam_fat.a
"$AR" rcs libuam_fat.a $(cat members.txt)
bash "$HERE/uam_redef.sh" libuam_fat.a uam_redef "$PREFIX/lib/libuam.a"

# 4. uam.h with the symbol-redirect prefix macros prepended (original uam_*
#    names map to the renamed __uam_uam_* symbols).
cat "$HERE/uam_prefix.h" "$WORK/source/uam.h" > "$PREFIX/include/uam.h"

echo "==> Installed libuam.a + uam.h -> $PREFIX/{lib,include}"
