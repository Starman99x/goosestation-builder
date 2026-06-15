# GooseStation Builder

Reproducible builder for the **GooseStation** libretro core. It fetches a pinned
upstream DuckStation tarball, applies the bundled `goosify.sh` patch, and builds
the core for one target. Build natively (you supply the toolchain) or in Docker
(self-contained).

`make help` lists every target and the pinned upstream commit.

## Quick start

    make linux            # native build -> dist/linux-x86_64/
    make docker-linux     # same, fully inside Docker (no host toolchain needed)

Artifacts land in `dist/<target>/`.

## Targets

| Target | Output | Native | Docker |
|--------|--------|--------|--------|
| `linux` | `.so` (x86_64, system libs) | `make linux` | `make docker-linux` |
| `linux-static` | `.so` (x86_64, deps baked in) | `make linux-static` | `make docker-linux-static` |
| `android` | `.so` (arm64) | `make android` | `make docker-android` |
| `windows` | `.dll` (x86_64) | `make windows` | `make docker-windows` |
| `macos` | `.dylib` (host arch) | `make macos` | — |
| `switch` | `.nro` (aarch64) | see [Switch](#switch) | `make docker-switch` |

Every target has a `*-unstripped` variant that keeps debug symbols. `make switch-lib`
builds just the static archive (`libgoosestation_libretro.a`) without packaging the NRO.

    make all          # linux + linux-static + android + windows + switch  (macOS is Mac-only)
    make clean        # remove build/ and dist/ (keeps fetched source + caches)
    make distclean    # also remove src/ and .cache/

## Native builds

Downloads and cross-compiled deps are cached under `.cache/`.

**Common:** `cmake` ≥ 3.22, `curl`, `tar`, `bash`, `ed`, `rsync` and a C++20 compiler (GCC or Clang).

- **Linux** — system dev libraries. Arch: `zstd libjpeg-turbo libpng libwebp
  cpuinfo-pytorch-git zlib systemd-libs vulkan-headers shaderc spirv-cross libglvnd`.
  (Debian/Ubuntu: mirror the package list in `Dockerfile.linux`.)
- **linux-static** — no system libs needed; `build-linux-static-deps.sh` builds
  zlib/zstd/png/jpeg/webp/shaderc/spirv-cross/cpuinfo statically into `.cache/` on first run.
- **Android** — NDK r29 is downloaded into `.cache/` on first build; reuse an existing
  one with `make android ANDROID_NDK=/path/to/ndk`. Defaults `ANDROID_ABI=arm64-v8a`,
  `ANDROID_PLATFORM=android-28`.
- **Windows** — `x86_64-w64-mingw32` cross toolchain (driven via LLVM/clang).
- **macOS** — Xcode command-line tools + Homebrew deps: `brew bundle` (see `Brewfile`).

### Switch

**Use the container build — `make docker-switch`.** The image bundles everything
below at pinned versions. A native build is possible but you must provide three components yourself; the builder does not fetch them:

1. **devkitPro** at `/opt/devkitpro` (devkitA64 + libnx + `switch-portlibs`). It is a
   pacman-managed toolchain, not a tarball — install it with devkitPro's own installer.
2. **Patched libuam** — `make switch-uam` builds it from source into `.cache/`.
3. **Patched RetroArch tree** at `.cache/RetroArch` (the NRO is RetroArch with the core
   linked in). Provision it exactly as `Dockerfile.switch` does:

       git clone --branch deko3d-driver-shaders \
         https://github.com/HueponiK/RetroArch.git .cache/RetroArch
       (cd .cache/RetroArch && git apply ../../patches/retroarch/*.patch)

Then `make switch`. `make switch-lib` (the static `.a` only) needs just devkitPro.

## Docker builds

    make docker-linux
    make docker-linux-static
    make docker-android
    make docker-windows
    make docker-switch
    make docker-all

Each image is self-contained — toolchains, deps, and source are baked in; only `dist/`
is mounted for output. A `docker build` reruns when `UPSTREAM_COMMIT`, the relevant
`Dockerfile`, or `goosify.sh` change; unchanged layers are reused from cache.

## Pinning upstream

The upstream DuckStation revision is the single value in the `UPSTREAM_COMMIT` file.
Do not change it - goosify.sh patch only works on specific commit.

## Packaging

Built from source through this repo:

- **Arch (AUR):** [`goosestation-libretro`](https://aur.archlinux.org/packages/goosestation-libretro)
  — `git clone https://aur.archlinux.org/goosestation-libretro.git && cd goosestation-libretro && makepkg -si`.
- **Gentoo overlay:** <https://codeberg.org/hueponik/goosestation-overlay> —
  `eselect repository add goosestation git https://codeberg.org/hueponik/goosestation-overlay.git`,
  then `emerge games-emulation/goosestation-libretro`.

## License

- Builder scripts (this repo): GPL-2.0 — see `LICENSE`.
- Upstream DuckStation: CC-BY-NC-ND-4.0.
- The resulting core inherits **CC-BY-NC-ND-4.0**: non-commercial, no derivatives, no
  redistribution. That is why packaging is source-only.
