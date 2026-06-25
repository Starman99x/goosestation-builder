# GooseStation Builder

Reproducible builder for the **GooseStation** libretro core. It fetches a pinned
upstream DuckStation tarball, applies the bundled `goosify.sh` patch, and builds
the core for one target. Build natively (you supply the toolchain) or in Docker
(self-contained).

`make help` lists every target and the pinned upstream commit.

## Skip engine

GooseStation can automatically fast-forward through **skippable sequences** — stretches with
no meaningful input where nothing is lost by speeding up: loading screens, transition and
area-change animations, fade-in/out, and load-hiding intros. During a skip the emulation runs
at full speed with audio muted and frames unpresented, so loads genuinely complete faster and
emulated state stays correct — nothing is faked.

It is **off by default**; enable the **Skip Engine** core option. Per-game rules live in a
hand-editable `<RetroArch system dir>/goosestation/skip_rules.yaml`, keyed by disc serial and
shipped with built-in defaults. Each rule is a pair of conditions (in rcheevos syntax) marking
where a sequence begins and ends, plus a frame cap.

### Trainer

A built-in trainer discovers a new game's rule live while you play. You teach it with two kinds
of mark: hold an **IN-SEQ** mark while you are *certainly* inside the sequence, and an
**OUT-SEQ** mark during *certain* normal gameplay; leave the fuzzy start/end ramps unmarked.
Repeat across a few different instances until the on-screen candidate count narrows, then save —
the rule appends to `skip_rules.yaml` and takes effect on the next game load.

Full guide — workflow, marking tips, the three detector lenses, and the rule-file format:
**[SKIP_TRAINER.md](SKIP_TRAINER.md)**.

**Keyboard (numpad):**

| Key | Action |
|-----|--------|
| `/` | Enable / disable the trainer for this game |
| `7` | Toggle the IN-SEQ mark (you are in the sequence) |
| `8` | Toggle the OUT-SEQ mark (normal gameplay) |
| `*` | Toggle the live overlay (marks, candidate counts, best guess) |
| `0` | Save the best discovered rule |
| `.` | Save every surviving candidate (prune the rest in the YAML) |
| `4` | Undo the last mark |
| `5` | Reset candidates (start over) |

Numpad keys need **NumLock on**. If a key doesn't reach the core, toggle RetroArch's **Game
Focus** (default **Scroll Lock**), which routes all keys to the core.

**Controller** — for keyboard-less devices (Switch, Android). Enable the **Skip Trainer
Controller Hotkeys** core option, then **hold SELECT** on port 1 and tap:

| Button (hold SELECT) | Action |
|----------------------|--------|
| R3 | Enable / disable the trainer |
| Cross (✕) | IN-SEQ mark |
| Circle (○) | OUT-SEQ mark |
| L1 | Toggle the live overlay |
| R2 | Save the best rule |
| R1 | Save every surviving candidate |
| L2 | Undo the last mark |
| L3 | Reset candidates |

## Quick start

    make linux            # native build -> dist/linux-x86_64/
    make docker-linux     # same, fully inside Docker (no host toolchain needed)

Artifacts land in `dist/<target>/`.

## Targets

| Target | Output | Native | Docker |
|--------|--------|--------|--------|
| `linux` | `.so` (x86_64, system libs) | `make linux` | `make docker-linux` |
| `linux-static` | `.so` (x86_64, deps baked in) | `make linux-static` | `make docker-linux-static` |
| `freebsd` | `.so` (host arch) | `gmake freebsd` | — |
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

### FreeBSD
- Use `gmake` (this Makefile is GNU make; FreeBSD's base `make` is bmake):
  `pkg install gmake cmake bash git curl ed python3`
- Build libs: `pkg install png libjpeg-turbo webp zstd vulkan-headers
  shaderc spirv-cross`
- First run builds cpuinfo (static, `-fPIC`) into `.cache/freebsd-<arch>/deps/`;
  everything else comes from `/usr/local`.
- The `latest` pkg repository is recommended over `quarterly` to avoid stale
  shaderc/spirv-cross, or alternatively build spirv-cross through the ports system.

### Android
- Android NDK (tested with r29). Auto-detected from `ANDROID_NDK`,
  `ANDROID_NDK_ROOT`, `ANDROID_NDK_HOME`, or highest version under
  `$ANDROID_HOME/ndk/`. Override: `make android ANDROID_NDK=/path/to/ndk`.
- First run cross-compiles deps into `.cache/android/deps/`.
- Defaults: `ANDROID_ABI=arm64-v8a`, `ANDROID_PLATFORM=android-28`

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
