#!/usr/bin/env bash
# Patch: dd4a0eb779296a525f8b10b6d9a45911ad6d088f → GooseStation 0.6.12 WORKING
# M = smart ed (indent→s, del→d, add→a), A = copy file, D = rm
set -e
echo 'GOOSIFYING...'

# Modify: .gitignore
ed -s '.gitignore' <<'PATCHEND'
51a

.claude/
.clangd
.
wq
PATCHEND
# Rewrite: CMakeLists.txt
rm -f 'CMakeLists.txt'
cat > 'CMakeLists.txt' <<'PATCHEND'
cmake_minimum_required(VERSION 3.19)
project(goosestation C CXX)

cmake_policy(SET CMP0069 NEW)
set(CMAKE_POLICY_DEFAULT_CMP0069 NEW)

if(${CMAKE_SOURCE_DIR} STREQUAL ${CMAKE_BINARY_DIR})
  message(FATAL_ERROR "In-tree builds are not supported. Use cmake -B <dir>.")
endif()

if(NOT CMAKE_BUILD_TYPE MATCHES "Debug|Devel|MinSizeRel|RelWithDebInfo|Release")
  message(FATAL_ERROR "CMAKE_BUILD_TYPE not set. Please set it first.")
endif()

set(CMAKE_MODULE_PATH "${CMAKE_SOURCE_DIR}/CMakeModules/" "${CMAKE_SOURCE_DIR}/cmake/")

set(BUILD_LIBRETRO ON CACHE BOOL "Build the GooseStation libretro core" FORCE)

include(DuckStationUtils)

if(CMAKE_VERSION VERSION_LESS 3.25.0 AND CMAKE_SYSTEM_NAME MATCHES "Linux")
  set(LINUX TRUE)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "NintendoSwitch" OR CMAKE_SYSTEM_NAME STREQUAL "Switch")
  set(SWITCH TRUE)
  add_definitions(-D__SWITCH__)
  message(STATUS "GooseStation target: Nintendo Switch")
elseif(WIN32)
  message(STATUS "GooseStation target: Windows")
elseif(APPLE AND NOT IOS)
  message(STATUS "GooseStation target: macOS")
elseif(LINUX)
  message(STATUS "GooseStation target: Linux")
elseif(ANDROID)
  message(STATUS "GooseStation target: Android")
elseif(BSD)
  message(STATUS "GooseStation target: BSD")
else()
  message(FATAL_ERROR "GooseStation: unsupported platform")
endif()
detect_compiler()
detect_architecture()
detect_page_size()
detect_cache_line_size()

include(DuckStationBuildOptions)
include(GooseStationDependencies)
include(DuckStationCompilerRequirement)

if(LINUX OR BSD OR ANDROID)
  include(CheckPIESupported)
  check_pie_supported()
  set(CMAKE_POSITION_INDEPENDENT_CODE TRUE)
  set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -Wl,-z,now,-z,relro")
endif()

add_debug_symbol_flag(CMAKE_C_FLAGS_RELEASE)
add_debug_symbol_flag(CMAKE_CXX_FLAGS_RELEASE)

if(COMPILER_CLANG OR COMPILER_CLANG_CL OR COMPILER_GCC)
  include(CheckCXXFlag)
  check_cxx_flag(-Wall COMPILER_SUPPORTS_WALL)
  check_cxx_flag(-Wno-invalid-offsetof COMPILER_SUPPORTS_OFFSETOF)
endif()

set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -fno-exceptions -fno-rtti")

if("${CMAKE_BUILD_TYPE}" STREQUAL "Release" AND NOT CMAKE_GENERATOR MATCHES "Xcode" AND
   (COMPILER_CLANG OR COMPILER_CLANG_CL OR COMPILER_GCC))
  set(dir_remap_str "-ffile-prefix-map=\"${CMAKE_SOURCE_DIR}\"=. -ffile-prefix-map=\"${CMAKE_BINARY_DIR}\"=build")
  set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} ${dir_remap_str}")
  set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} ${dir_remap_str}")
endif()

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/bin")

if(CMAKE_SIZEOF_VOID_P EQUAL 4)
  add_definitions("-D_FILE_OFFSET_BITS=64")
endif()

add_subdirectory(dep)
add_subdirectory(src)

get_target_property(util_interface_includes util INTERFACE_INCLUDE_DIRECTORIES)
if(util_interface_includes)
  set_property(TARGET util APPEND PROPERTY INTERFACE_SYSTEM_INCLUDE_DIRECTORIES ${util_interface_includes})
endif()
PATCHEND
mkdir -p 'CMakeModules'
# Add: CMakeModules/GooseAndroidDepsAliases.cmake
cat > 'CMakeModules/GooseAndroidDepsAliases.cmake' <<'PATCHEND'
# Android libretro build: synthesize targets that build-android-deps.sh doesn't
# provide (deps are built static-only, and upstream shaderc ships no CMake
# config at all).

if(NOT BUILD_LIBRETRO)
  return()
endif()
if(NOT (ANDROID OR (WIN32 AND NOT MSVC)))
  return()
endif()

if(TARGET zstd::libzstd_static AND NOT TARGET zstd::libzstd_shared)
  add_library(zstd::libzstd_shared INTERFACE IMPORTED)
  set_target_properties(zstd::libzstd_shared PROPERTIES
    INTERFACE_LINK_LIBRARIES "zstd::libzstd_static")
endif()

if(TARGET libjpeg-turbo::jpeg-static AND NOT TARGET libjpeg-turbo::jpeg)
  add_library(libjpeg-turbo::jpeg INTERFACE IMPORTED)
  set_target_properties(libjpeg-turbo::jpeg PROPERTIES
    INTERFACE_LINK_LIBRARIES "libjpeg-turbo::jpeg-static")
endif()

if(ENABLE_VULKAN AND NOT TARGET Shaderc::shaderc_shared)
  find_path(_shaderc_inc shaderc/shaderc.hpp
            HINTS ${CMAKE_PREFIX_PATH} PATH_SUFFIXES include REQUIRED)
  find_library(_shaderc_lib shaderc_shared
               HINTS ${CMAKE_PREFIX_PATH} PATH_SUFFIXES lib REQUIRED)
  add_library(Shaderc::shaderc_shared SHARED IMPORTED)
  set_target_properties(Shaderc::shaderc_shared PROPERTIES
    IMPORTED_LOCATION "${_shaderc_lib}"
    INTERFACE_INCLUDE_DIRECTORIES "${_shaderc_inc}"
    INTERFACE_COMPILE_DEFINITIONS "SHADERC_SHAREDLIB")
  unset(_shaderc_inc CACHE)
  unset(_shaderc_lib CACHE)
endif()
PATCHEND
mkdir -p 'CMakeModules'
# Add: CMakeModules/GooseCommonOverrides.cmake
cat > 'CMakeModules/GooseCommonOverrides.cmake' <<'PATCHEND'
# GooseStation overrides for the common target.
# Included from src/common/CMakeLists.txt — same directory scope as add_library().

if(WIN32)
  target_sources(common PRIVATE
    windows_headers.h
  )
  if(MSVC)
    target_sources(common PRIVATE
      thirdparty/StackWalker.cpp
      thirdparty/StackWalker.h
    )
    target_link_libraries(common PRIVATE OneCore.lib)
  else()
    # mingw: equivalents of OneCore.lib for VirtualAlloc2/PathCchCanonicalizeEx etc.
    target_link_libraries(common PRIVATE pathcch onecore)
  endif()
endif()

if(WIN32 AND CPU_ARCH_X64)
  enable_language(ASM_MASM)
  target_sources(common PRIVATE fastjmp_x86.asm)
  set_source_files_properties(fastjmp_x86.asm PROPERTIES COMPILE_FLAGS "/D_M_X86_64")
elseif(MSVC AND (CPU_ARCH_ARM32 OR CPU_ARCH_ARM64))
  enable_language(ASM_MARMASM)
  target_sources(common PRIVATE fastjmp_arm.asm)
endif()

if(SWITCH)
  target_compile_definitions(common PUBLIC __SWITCH__)
endif()

# cpuinfo logs via __android_log_vprint (liblog).
if(ANDROID)
  target_link_libraries(common PRIVATE log)
endif()

target_compile_definitions(common PUBLIC ENABLE_MMAP_FASTMEM=1)
PATCHEND
mkdir -p 'CMakeModules'
# Add: CMakeModules/GooseCoreOverrides.cmake
cat > 'CMakeModules/GooseCoreOverrides.cmake' <<'PATCHEND'
# GooseStation overrides for the core target.
# Included from src/core/CMakeLists.txt — same directory scope as add_library().

set(_gs_exclude
  achievements.cpp
  discord_presence.cpp
  fullscreenui.cpp
  fullscreenui_achievements.cpp
  fullscreenui_game_list.cpp
  fullscreenui_settings.cpp
  fullscreenui_widgets.cpp
  game_list.cpp
  gdb_server.cpp
  hotkeys.cpp
  imgui_overlays.cpp
  memory_scanner.cpp
  pcdrv.cpp
  psf_loader.cpp
  sound_effect_manager.cpp
)
foreach(_src ${_gs_exclude})
  set_source_files_properties(${_src} PROPERTIES HEADER_FILE_ONLY ON)
endforeach()

target_sources(core PRIVATE libretro_stubs.cpp)
target_sources(core PRIVATE
  achievements_libretro.h
  fullscreenui_libretro.h
  game_list_libretro.h
  gdb_server_libretro.h
  imgui_overlays_libretro.h
  pcdrv_libretro.h
  psf_loader_libretro.h
  sound_effect_manager_libretro.h
)

# Core sources reference IconsEmoji/FontAwesome/PromptFont from dep/imgui
target_include_directories(core PRIVATE "${PROJECT_SOURCE_DIR}/dep/imgui/include")
PATCHEND
mkdir -p 'CMakeModules'
# Add: CMakeModules/GooseLibretroLinking.cmake
cat > 'CMakeModules/GooseLibretroLinking.cmake' <<'PATCHEND'
# Static-link shaderc and spirv-cross into libretro cores on Android, macOS,
# Windows mingw, and the Linux `linux-static` target. dlopen is impractical on
# Android (RetroArch loads cores with RTLD_LOCAL, Play Store sandbox makes
# shipping extra .so files awkward); on macOS/Windows nobody installs
# shaderc/spirv-cross system-wide; and for the static Linux core the whole
# point is to not depend on the host's libshaderc_shared.so / spirv-cross
#
# GOOSE_LIBRETRO_STATIC_DEPS is set by the linux-static Makefile target; it both
# enables this static-link path and (via the compile definition below) flips the
# matching #if branches in dyn_libs.cpp from dlopen to direct symbol binding.

if(NOT BUILD_LIBRETRO)
  return()
endif()
if(NOT (ANDROID OR (WIN32 AND NOT MSVC) OR APPLE OR GOOSE_LIBRETRO_STATIC_DEPS))
  return()
endif()

if(GOOSE_LIBRETRO_STATIC_DEPS)
  target_compile_definitions(util PRIVATE GOOSE_LIBRETRO_STATIC_DEPS)
endif()

# shaderc_combined.a bundles shaderc + SPIRV-Tools + glslang into one archive.
find_library(SHADERC_COMBINED_LIB shaderc_combined HINTS "${CMAKE_PREFIX_PATH}" PATH_SUFFIXES lib)
if(SHADERC_COMBINED_LIB)
  target_link_libraries(util PRIVATE ${SHADERC_COMBINED_LIB})
else()
  message(WARNING "shaderc_combined not found, falling back to shared")
  target_link_libraries(util PRIVATE Shaderc::shaderc_shared)
endif()

# spirv-cross: prefer static libs if available, otherwise fall back to shared.
find_library(SPIRV_CROSS_C_STATIC spirv-cross-c HINTS "${CMAKE_PREFIX_PATH}" PATH_SUFFIXES lib)
if(SPIRV_CROSS_C_STATIC)
  # spirv-cross-c depends on spirv-cross-glsl, -hlsl, -msl, -cpp, -reflect, -core.
  foreach(_comp core reflect cpp glsl hlsl msl)
    find_library(_lib spirv-cross-${_comp} HINTS "${CMAKE_PREFIX_PATH}" PATH_SUFFIXES lib)
    if(_lib)
      list(APPEND _spirv_cross_libs ${_lib})
    endif()
    unset(_lib CACHE)
  endforeach()
  target_link_libraries(util PRIVATE ${SPIRV_CROSS_C_STATIC} ${_spirv_cross_libs})
else()
  target_link_libraries(util PRIVATE spirv-cross-c-shared)
endif()
PATCHEND
mkdir -p 'CMakeModules'
# Add: CMakeModules/GooseStationDependencies.cmake
cat > 'CMakeModules/GooseStationDependencies.cmake' <<'PATCHEND'
set(THREADS_PREFER_PTHREAD_FLAG ON)
find_package(Threads REQUIRED)

if(NOT WIN32 AND NOT APPLE AND NOT ANDROID)
  find_package(PkgConfig REQUIRED)
endif()

find_package(PNG REQUIRED)
find_package(ZLIB REQUIRED)
find_package(zstd REQUIRED)
find_package(WebP REQUIRED)
find_package(libjpeg-turbo REQUIRED)
find_package(cpuinfo REQUIRED)

# Switch portlibs ship only static targets (zstd::libzstd_static,
# libjpeg-turbo::jpeg-static). Wrap them so the rest of the codebase, which
# wires zstd::libzstd_shared / libjpeg-turbo::jpeg, links transparently.
#
# The shim has to copy INTERFACE_INCLUDE_DIRECTORIES instead of inheriting it through the
# INTERFACE link, because upstream's src/util/CMakeLists.txt now reads that property off these
# targets directly; when it is unset, get_target_property() hands back "<VAR>-NOTFOUND" and
# CMake fails at generate time with that string used as an include directory.
function(goose_wrap_static_target alias real)
  add_library(${alias} INTERFACE IMPORTED GLOBAL)
  target_link_libraries(${alias} INTERFACE ${real})
  get_target_property(_includes ${real} INTERFACE_INCLUDE_DIRECTORIES)
  if(NOT _includes)
    set(_includes "")
  endif()
  set_target_properties(${alias} PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "${_includes}")
endfunction()

if(SWITCH)
  if(TARGET zstd::libzstd_static AND NOT TARGET zstd::libzstd_shared)
    goose_wrap_static_target(zstd::libzstd_shared zstd::libzstd_static)
  endif()
  if(TARGET libjpeg-turbo::jpeg-static AND NOT TARGET libjpeg-turbo::jpeg)
    goose_wrap_static_target(libjpeg-turbo::jpeg libjpeg-turbo::jpeg-static)
  endif()
endif()

if(ENABLE_VULKAN)
  if(NOT ANDROID)
    find_package(Shaderc REQUIRED)
  endif()
  # Android builds spirv-cross statically (linked into the core); desktop uses
  # the shared lib (loaded via dlopen at runtime). Try shared first, fall back
  # to static. src/util/CMakeLists.txt already handles either target.
  find_package(spirv_cross_c_shared QUIET)
  if(NOT spirv_cross_c_shared_FOUND)
    # Static spirv-cross: spirv_cross_c imports the spirv-cross-c target, which
    # references whichever backend siblings were built. Each ships its own cmake
    # config and must be loaded before spirv-cross-c so the imported targets
    # resolve. core+glsl+c are always present; the other backends depend on what
    # the deps build enabled (the linux-static / DuckStation build is GLSL-only,
    # so hlsl/msl/cpp/reflect are absent), so load those opportunistically.
    find_package(spirv_cross_core REQUIRED)
    find_package(spirv_cross_glsl REQUIRED)
    foreach(_spvc_comp hlsl msl cpp reflect util)
      find_package(spirv_cross_${_spvc_comp} QUIET)
    endforeach()
    find_package(spirv_cross_c REQUIRED)
  endif()
endif()


# The upstream verbatim src/util/CMakeLists.txt unconditionally calls
# get_target_property() on Shaderc::shaderc_shared and spirv-cross-c-shared.
# Ensure these targets exist on all platforms, even when Vulkan is disabled.
if(NOT TARGET Shaderc::shaderc_shared)
  add_library(Shaderc::shaderc_shared INTERFACE IMPORTED)
  find_path(SHADERC_INCLUDE_DIR shaderc/shaderc.h)
  if(SHADERC_INCLUDE_DIR)
    set_target_properties(Shaderc::shaderc_shared PROPERTIES
      INTERFACE_INCLUDE_DIRECTORIES "${SHADERC_INCLUDE_DIR}")
  endif()
endif()
if(NOT TARGET spirv-cross-c-shared)
  if(TARGET spirv-cross-c)
    add_library(spirv-cross-c-shared ALIAS spirv-cross-c)
  else()
    add_library(spirv-cross-c-shared INTERFACE IMPORTED)
    find_path(SPIRV_CROSS_INCLUDE_DIR spirv_cross/spirv_cross_c.h)
    if(SPIRV_CROSS_INCLUDE_DIR)
      set_target_properties(spirv-cross-c-shared PROPERTIES
        INTERFACE_INCLUDE_DIRECTORIES "${SPIRV_CROSS_INCLUDE_DIR}")
    endif()
  endif()
endif()



if(LINUX)
  find_package(UDEV REQUIRED)
endif()

if(NOT FFMPEG_FOUND)
  set(FFMPEG_INCLUDE_DIRS "${CMAKE_SOURCE_DIR}/dep/ffmpeg/include")
endif()

include("${CMAKE_SOURCE_DIR}/CMakeModules/GooseAndroidDepsAliases.cmake")


# RetroArch owns all windowing; the libretro core never creates its own X11
# or Wayland contexts. Force these off so the upstream CMakeLists skip the
# X11/Wayland compile-definition and source-add blocks.
if(BUILD_LIBRETRO)
  set(ENABLE_X11 OFF)
  set(ENABLE_WAYLAND OFF)
endif()
#
# Stub targets for standalone-only link dependencies referenced but not
# available in libretro builds (plutosvg, SoundTouch, SDL3, imgui, libzip,
# CURL). Their actual code is excluded via HEADER_FILE_ONLY; these stubs
# satisfy CMake's link-time target resolution without pulling in the real
# libraries.
if(BUILD_LIBRETRO)
  foreach(_gs_stub IN ITEMS plutosvg::plutosvg SoundTouch::SoundTouchDLL SDL3::SDL3 SDL3::Headers imgui freetype libzip::zip CURL::libcurl libbacktrace::libbacktrace reshadefx)
    if(NOT TARGET ${_gs_stub})
      add_library(${_gs_stub} INTERFACE IMPORTED)
      # The upstream verbatim src/util/CMakeLists.txt reads INTERFACE_INCLUDE_DIRECTORIES off
      # several of these; leave the property set-but-empty so get_target_property() yields ""
      # rather than a "<VAR>-NOTFOUND" string that would be added as a bogus include path.
      set_target_properties(${_gs_stub} PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "")
    endif()
  endforeach()
endif()
PATCHEND
mkdir -p 'CMakeModules'
# Add: CMakeModules/GooseUtilOverrides.cmake
cat > 'CMakeModules/GooseUtilOverrides.cmake' <<'PATCHEND'
# GooseStation overrides for the util target.
# Included from src/util/CMakeLists.txt — same directory scope as add_library().

# sdl_input_source.cpp is excluded (requires SDL3), but input_manager.cpp
# unconditionally references CreateSDLSource as a factory function pointer.
# Provide a stub that returns null — the SDL source is never activated at
# runtime in libretro builds (RetroArch owns all input).

set(_gs_exclude
  animated_image.cpp
  http_cache.cpp
  http_downloader.cpp
  imgui_manager.cpp
  input_source.cpp
  media_capture.cpp
  postprocessing.cpp
  postprocessing_shader.cpp
  postprocessing_shader_fx.cpp
  postprocessing_shader_glsl.cpp
  postprocessing_shader_slang.cpp
  sockets.cpp
  spirv_module.cpp
  sqlite_helpers.cpp
  zip_helpers.cpp
  cubeb_audio_stream.cpp
  sdl_audio_stream.cpp
  sdl_input_source.cpp
)
foreach(_src ${_gs_exclude})
  set_source_files_properties(${_src} PROPERTIES HEADER_FILE_ONLY ON)
endforeach()

target_sources(util PRIVATE http_downloader_stub.cpp)
target_sources(util PRIVATE
  http_cache_libretro.h
  imgui_manager_libretro.h
  media_capture_libretro.h
  postprocessing_libretro.h
)

# input_manager.cpp references IconsFontAwesome.h from dep/imgui
target_include_directories(util PRIVATE "${PROJECT_SOURCE_DIR}/dep/imgui/include")

# sdl_input_source.cpp is excluded (requires SDL3), but input_manager.cpp
# unconditionally references CreateSDLSource as a factory function pointer.
target_sources(util PRIVATE "${CMAKE_SOURCE_DIR}/src/goosestation-libretro/input_source_stubs.cpp")

if(SWITCH)
  target_sources(util PRIVATE
    deko3d_device.cpp
    deko3d_device.h
    deko3d_memory_heap.cpp
    deko3d_memory_heap.h
    deko3d_pipeline.cpp
    deko3d_pipeline.h
    deko3d_stream_buffer.cpp
    deko3d_stream_buffer.h
    deko3d_texture.cpp
    deko3d_texture.h
  )
  set_source_files_properties(
    deko3d_device.cpp deko3d_memory_heap.cpp deko3d_pipeline.cpp
    deko3d_stream_buffer.cpp deko3d_texture.cpp
    PROPERTIES SKIP_PRECOMPILE_HEADERS TRUE
  )
  target_link_libraries(util PRIVATE deko3d nx uam)
  if(SWITCH_UAM_PREFIX)
    target_include_directories(util PRIVATE ${SWITCH_UAM_PREFIX}/include)
  endif()
endif()

# Static-link shaderc/spirv-cross on constrained platforms
include("${CMAKE_SOURCE_DIR}/CMakeModules/GooseLibretroLinking.cmake")
PATCHEND
# Modify: README.md
ed -s 'README.md' <<'PATCHEND'
165a
### GooseStation libretro: custom executable with a mounted disc

The `exedisc` subsystem boots a replacement executable using the existing
DuckStation executable loader while keeping a disc image mounted for asset reads:

```sh
retroarch -L /path/to/goosestation_libretro.so --subsystem exedisc \
  "/path/to/game.chd" "/path/to/custom.exe"
```

Supply the **disc first, executable second**. Both files are required. RetroArch
also exposes the registered subsystem as **PlayStation Disc with Boot Executable**
in frontends with subsystem menus. A compatible BIOS is still required. Ordinary
Load Content behavior is unchanged; standalone executables can be loaded directly.

Only the boot executable is replaced. Later disc reads, including overlays, still
use the mounted image: rebuild that image separately if those files changed.
An extensionless PS-X EXE (such as a rebuilt `SCES_028.45`) must be copied to a
supported filename such as `custom.exe`; this does not change its contents.

.
wq
PATCHEND
mkdir -p 'cmake'
# Add: cmake/FindPNG.cmake
cat > 'cmake/FindPNG.cmake' <<'PATCHEND'
# FindPNG.cmake — pkg-config wrapper for GooseStation libretro builds

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_PNG REQUIRED IMPORTED_TARGET libpng)

add_library(PNG::png_shared INTERFACE IMPORTED)
set_target_properties(PNG::png_shared PROPERTIES
    INTERFACE_INCLUDE_DIRECTORIES "${PC_PNG_INCLUDE_DIRS}"
    INTERFACE_LINK_LIBRARIES "${PC_PNG_LIBRARIES}"
    INTERFACE_LINK_DIRECTORIES "${PC_PNG_LIBRARY_DIRS}"
)
if(NOT TARGET PNG::PNG)
  add_library(PNG::PNG ALIAS PNG::png_shared)
endif()
mark_as_advanced(PC_PNG_INCLUDE_DIRS PC_PNG_LIBRARIES)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/FindShaderc.cmake
cat > 'cmake/FindShaderc.cmake' <<'PATCHEND'
# Findshaderc.cmake — pkg-config wrapper for GooseStation libretro builds
# DuckStation expects Shaderc::shaderc_shared target

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_shaderc REQUIRED IMPORTED_TARGET shaderc)

find_library(shaderc_LIBRARY NAMES shaderc_shared shaderc
             HINTS ${PC_shaderc_LIBRARY_DIRS})

add_library(Shaderc::shaderc_shared UNKNOWN IMPORTED)
set_target_properties(Shaderc::shaderc_shared PROPERTIES
    IMPORTED_LOCATION "${shaderc_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${PC_shaderc_INCLUDE_DIRS}"
    INTERFACE_COMPILE_DEFINITIONS "SHADERC_SHAREDLIB"
)
mark_as_advanced(shaderc_LIBRARY)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/FindWebP.cmake
cat > 'cmake/FindWebP.cmake' <<'PATCHEND'
# FindWebP.cmake — pkg-config wrapper for GooseStation libretro builds
# DuckStation expects WebP::webp target

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_WebP REQUIRED IMPORTED_TARGET libwebp)

find_library(WebP_LIBRARY NAMES webp
             HINTS ${PC_WebP_LIBRARY_DIRS})
find_library(SharpYuv_LIBRARY NAMES sharpyuv
             HINTS ${PC_WebP_LIBRARY_DIRS})

add_library(WebP::webp UNKNOWN IMPORTED)
set_target_properties(WebP::webp PROPERTIES
    IMPORTED_LOCATION "${WebP_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${PC_WebP_INCLUDE_DIRS}"
)
if(SharpYuv_LIBRARY)
    set_target_properties(WebP::webp PROPERTIES
        INTERFACE_LINK_LIBRARIES "${SharpYuv_LIBRARY}"
    )
endif()
mark_as_advanced(WebP_LIBRARY SharpYuv_LIBRARY)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/Findcpuinfo.cmake
cat > 'cmake/Findcpuinfo.cmake' <<'PATCHEND'
# Findcpuinfo.cmake — pkg-config wrapper for GooseStation libretro builds
# DuckStation expects cpuinfo::cpuinfo target

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_cpuinfo REQUIRED IMPORTED_TARGET libcpuinfo)

find_library(cpuinfo_LIBRARY NAMES cpuinfo
             HINTS ${PC_cpuinfo_LIBRARY_DIRS})

add_library(cpuinfo::cpuinfo UNKNOWN IMPORTED)
set_target_properties(cpuinfo::cpuinfo PROPERTIES
    IMPORTED_LOCATION "${cpuinfo_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${PC_cpuinfo_INCLUDE_DIRS}"
)
mark_as_advanced(cpuinfo_LIBRARY)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/Findlibjpeg-turbo.cmake
cat > 'cmake/Findlibjpeg-turbo.cmake' <<'PATCHEND'
# Findlibjpeg-turbo.cmake — pkg-config wrapper for GooseStation libretro builds
# DuckStation expects libjpeg-turbo::jpeg target

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_libjpeg REQUIRED IMPORTED_TARGET libjpeg)

find_library(libjpeg_LIBRARY NAMES jpeg
             HINTS ${PC_libjpeg_LIBRARY_DIRS})

add_library(libjpeg-turbo::jpeg UNKNOWN IMPORTED)
set_target_properties(libjpeg-turbo::jpeg PROPERTIES
    IMPORTED_LOCATION "${libjpeg_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${PC_libjpeg_INCLUDE_DIRS}"
)
mark_as_advanced(libjpeg_LIBRARY)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/Findspirv_cross_c_shared.cmake
cat > 'cmake/Findspirv_cross_c_shared.cmake' <<'PATCHEND'
# Findspirv_cross_c_shared.cmake — pkg-config wrapper for GooseStation libretro builds.
# DuckStation expects the spirv-cross-c-shared target (note hyphens). When the
# shared library isn't installed (e.g. our mingw deps build static-only),
# report not-found and let GooseStationDependencies.cmake fall back to the
# per-component static spirv_cross_* configs.

find_package(PkgConfig QUIET)
if(NOT PKG_CONFIG_FOUND)
  set(spirv_cross_c_shared_FOUND FALSE)
  return()
endif()

pkg_check_modules(PC_spirv_cross QUIET IMPORTED_TARGET spirv-cross-c-shared)
if(NOT PC_spirv_cross_FOUND)
  set(spirv_cross_c_shared_FOUND FALSE)
  return()
endif()

find_library(spirv_cross_LIBRARY NAMES spirv-cross-c-shared
             HINTS ${PC_spirv_cross_LIBRARY_DIRS})
if(NOT spirv_cross_LIBRARY)
  set(spirv_cross_c_shared_FOUND FALSE)
  return()
endif()

add_library(spirv-cross-c-shared UNKNOWN IMPORTED)
set_target_properties(spirv-cross-c-shared PROPERTIES
    IMPORTED_LOCATION "${spirv_cross_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${PC_spirv_cross_INCLUDE_DIRS}"
)
set(spirv_cross_c_shared_FOUND TRUE)
mark_as_advanced(spirv_cross_LIBRARY)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/Findzstd.cmake
cat > 'cmake/Findzstd.cmake' <<'PATCHEND'
# Findzstd.cmake — pkg-config wrapper for GooseStation libretro builds
# DuckStation expects zstd::libzstd_shared target

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_zstd REQUIRED IMPORTED_TARGET libzstd)

find_library(zstd_LIBRARY NAMES zstd
             HINTS ${PC_zstd_LIBRARY_DIRS})

add_library(zstd::libzstd_shared UNKNOWN IMPORTED)
set_target_properties(zstd::libzstd_shared PROPERTIES
    IMPORTED_LOCATION "${zstd_LIBRARY}"
    INTERFACE_INCLUDE_DIRECTORIES "${PC_zstd_INCLUDE_DIRS}"
)
mark_as_advanced(zstd_LIBRARY)
PATCHEND
mkdir -p 'cmake'
# Add: cmake/embed_gamedb.cmake
cat > 'cmake/embed_gamedb.cmake' <<'PATCHEND'
# Embed zstd-compressed gamedb.yaml/discsets.yaml into a C++ source file.
# Run as a script:
#   cmake -DGAMEDB_YAML=... -DDISCSETS_YAML=... -DGAMEDB_ZST=... -DDISCSETS_ZST=...
#         -DOUTPUT=... -P embed_gamedb.cmake

function(embed_blob zst_file yaml_file symbol out_var)
  file(READ "${zst_file}" hex_data HEX)
  # Single line; CMake regex has no bounded repetition for wrapping, and gcc,
  # clang, and mingw all accept arbitrary line lengths.
  string(REGEX REPLACE "([0-9a-f][0-9a-f])" "0x\\1," hex_data "${hex_data}")

  file(SHA1 "${yaml_file}" yaml_sha1)
  string(SUBSTRING "${yaml_sha1}" 0 16 yaml_hash)

  set(${out_var}
      "extern const unsigned char ${symbol}_zst[] = {\n${hex_data}\n};\nextern const size_t ${symbol}_zst_size = sizeof(${symbol}_zst);\nextern const unsigned long long ${symbol}_hash = 0x${yaml_hash}ULL;\n"
      PARENT_SCOPE)
endfunction()

embed_blob("${GAMEDB_ZST}" "${GAMEDB_YAML}" "s_gamedb_yaml" GAMEDB_DEF)
embed_blob("${DISCSETS_ZST}" "${DISCSETS_YAML}" "s_discsets_yaml" DISCSETS_DEF)

file(WRITE "${OUTPUT}" "// Auto-generated by embed_gamedb.cmake — do not edit.
// zstd-compressed copies of data/resources/{gamedb,discsets}.yaml.
#include <cstddef>

namespace LibretroEmbeddedResources {

${GAMEDB_DEF}
${DISCSETS_DEF}
} // namespace LibretroEmbeddedResources
")
PATCHEND
mkdir -p 'cmake'
# Add: cmake/embed_skip_rules.cmake
cat > 'cmake/embed_skip_rules.cmake' <<'PATCHEND'
file(READ "${SKIP_RULES_YAML}" hex_data HEX)
string(REGEX REPLACE "([0-9a-f][0-9a-f])" "0x\\1," hex_data "${hex_data}")

file(WRITE "${OUTPUT}" "// Auto-generated by embed_skip_rules.cmake — do not edit.
// Verbatim copy of data/resources/skip_rules.yaml (the skip engine's built-in defaults).

namespace SkipEngine {

extern const char g_default_skip_yaml[] = {
${hex_data}0x00
};

} // namespace SkipEngine
")
PATCHEND
mkdir -p 'cmake/lib/cmake/PNG'
# Add: cmake/lib/cmake/PNG/PNGConfig.cmake
cat > 'cmake/lib/cmake/PNG/PNGConfig.cmake' <<'PATCHEND'
get_filename_component(PACKAGE_PREFIX_DIR "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../FindPNG.cmake")
PATCHEND
mkdir -p 'cmake/lib/cmake/Shaderc'
# Add: cmake/lib/cmake/Shaderc/ShadercConfig.cmake
cat > 'cmake/lib/cmake/Shaderc/ShadercConfig.cmake' <<'PATCHEND'
get_filename_component(PACKAGE_PREFIX_DIR "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../Findshaderc.cmake")
PATCHEND
mkdir -p 'cmake/lib/cmake/WebP'
# Add: cmake/lib/cmake/WebP/WebPConfig.cmake
cat > 'cmake/lib/cmake/WebP/WebPConfig.cmake' <<'PATCHEND'
get_filename_component(PACKAGE_PREFIX_DIR "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../FindWebP.cmake")
PATCHEND
mkdir -p 'cmake/lib/cmake/cpuinfo'
# Add: cmake/lib/cmake/cpuinfo/cpuinfoConfig.cmake
cat > 'cmake/lib/cmake/cpuinfo/cpuinfoConfig.cmake' <<'PATCHEND'
get_filename_component(PACKAGE_PREFIX_DIR "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../Findcpuinfo.cmake")
PATCHEND
mkdir -p 'cmake/lib/cmake/spirv_cross_c_shared'
# Add: cmake/lib/cmake/spirv_cross_c_shared/spirv_cross_c_sharedConfig.cmake
cat > 'cmake/lib/cmake/spirv_cross_c_shared/spirv_cross_c_sharedConfig.cmake' <<'PATCHEND'
get_filename_component(PACKAGE_PREFIX_DIR "${CMAKE_CURRENT_LIST_DIR}/../../.." ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../Findspirv_cross_c_shared.cmake")
PATCHEND
mkdir -p 'cmake/lib/cmake/zstd'
# Add: cmake/lib/cmake/zstd/zstdConfig.cmake
cat > 'cmake/lib/cmake/zstd/zstdConfig.cmake' <<'PATCHEND'
get_filename_component(PACKAGE_PREFIX_DIR "${CMAKE_CURRENT_LIST_DIR}/../../../" ABSOLUTE)
include("${CMAKE_CURRENT_LIST_DIR}/../../../Findzstd.cmake")
PATCHEND
mkdir -p 'data/resources'
# Add: data/resources/skip_rules.yaml
cat > 'data/resources/skip_rules.yaml' <<'PATCHEND'
# GooseStation skip rules (auto-managed; the trainer appends here).
# Per serial: optional game_name + a 'rules' list (each rcheevos start/stop + frame cap).
SCUS-94163:
  game_name: "Final Fantasy VII (Disc 1)"
  rules:
    - name: "Battle transition - Start"
      start: "0xO513a0=1"
      stop: "0xO513a0=0"
      max_frames: 1500
    - name: "Battle transition - Start Alt"
      start: "0xS513e9=1"
      stop: "0xS513e9=0"
      max_frames: 1500
    - name: "Battle transition - End"
      start: "0xT62e44=1"
      stop: "0xT62e44=0"
      max_frames: 1500
SCUS-94164:
  game_name: "Final Fantasy VII (Disc 2)"
  rules:
    - name: "Battle transition - Start"
      start: "0xO513a0=1"
      stop: "0xO513a0=0"
      max_frames: 1500
    - name: "Battle transition - Start Alt"
      start: "0xS513e9=1"
      stop: "0xS513e9=0"
      max_frames: 1500
    - name: "Battle transition - End"
      start: "0xT62e44=1"
      stop: "0xT62e44=0"
      max_frames: 1500
SCUS-94165:
  game_name: "Final Fantasy VII (Disc 3)"
  rules:
    - name: "Battle transition - Start"
      start: "0xO513a0=1"
      stop: "0xO513a0=0"
      max_frames: 1500
    - name: "Battle transition - Start Alt"
      start: "0xS513e9=1"
      stop: "0xS513e9=0"
      max_frames: 1500
    - name: "Battle transition - End"
      start: "0xT62e44=1"
      stop: "0xT62e44=0"
      max_frames: 1500
SCUS-94351:
  game_name: "Wipeout XL"
  rules:
    - name: "Loading"
      start: "N:0xX1eee58>=h80010000_0xX1eee58<h80200000"
      stop: "O:0xX1eee58<h80010000_0xX1eee58>=h80200000"
      max_frames: 1500
    - name: "Loading2"
      start: "0xHe02d<h40"
      stop: "0xHe02d>=h40"
      max_frames: 1500
SLUS-00027:
  game_name: "Blood Omen - Legacy of Kain"
  rules:
    - name: "Loading"
      start: "0xMa7d30=1"
      stop: "0xMa7d30=0"
      max_frames: 1500
SLUS-00747:
  game_name: "Resident Evil"
  rules:
    - name: "Door"
      start: "0xNc3003=1"
      stop: "0xNc3003=0"
      max_frames: 1000
SLUS-00748:
  game_name: "Resident Evil 2 - Dual Shock Ver. (Disc 1)"
  rules:
    - name: "Door"
      start: "0xN1ffa8e=1"
      stop: "0xN1ffa8e=0"
      max_frames: 1000
SLUS-00756:
  game_name: "Resident Evil 2 - Dual Shock Ver. (Disc 2)"
  rules:
    - name: "Door"
      start: "0xNcfb2f=1"
      stop: "0xNcfb2f=0"
      max_frames: 1500
SLUS-00923:
  game_name: "Resident Evil 3 - Nemesis"
  rules:
    - name: "Door"
      start: "0xHc7960>h0"
      stop: "0xHc7960<=h0"
      max_frames: 1500
SLUS-01066:
  game_name: "Tony Hawk's Pro Skater 2"
  rules:
    - name: "Fade"
      start: "0xHcf5f4<h1"
      stop: "0xHcf5f4>=h1"
      max_frames: 200
    - name: "Loading Screen - Title"
      start: "N:0xX1c2314>=h80010000_0xX1c2314<h80200000"
      stop: "O:0xX1c2314<h80010000_0xX1c2314>=h80200000"
      max_frames: 1500
    - name: "Loading Screen - Level"
      start: "0xHd29a4>h0"
      stop: "0xHd29a4<=h0"
      max_frames: 1500
    - name: "Loading Screen - Back"
      start: "0xOd941c=1"
      stop: "0xOd941c=0"
      max_frames: 300
SLUS-01182:
  game_name: "Darkstone"
  rules:
    - name: "Save/Load"
      start: "0xH86cc>h0"
      stop: "0xH86cc<=h0"
      max_frames: 1500
    - name: "Loading - Area"
      start: "0xM1fff0d=1"
      stop: "0xM1fff0d=0"
      max_frames: 1500
    - name: "Loading - Area Alt"
      start: "0xO1fff55=1"
      stop: "0xO1fff55=0"
      max_frames: 1500
PATCHEND
# Modify: dep/CMakeLists.txt
ed -s 'dep/CMakeLists.txt' <<'PATCHEND'
27,28s/^/  /
32,33s/^/  /
33a
endif()
.
31a
if(NOT BUILD_LIBRETRO)
.
28a
endif()
.
26a
if(NOT BUILD_LIBRETRO)
.
wq
PATCHEND
# Modify: dep/glad/include/EGL/eglplatform.h
ed -s 'dep/glad/include/EGL/eglplatform.h' <<'PATCHEND'
147a
#elif defined(__SWITCH__)
#include <switch.h>
typedef void* EGLNativeDisplayType;
typedef void* EGLNativePixmapType;
typedef NWindow* EGLNativeWindowType;

.
wq
PATCHEND
# Modify: dep/vixl/include/vixl/code-buffer-vixl.h
ed -s 'dep/vixl/include/vixl/code-buffer-vixl.h' <<'PATCHEND'
151a
  byte* address_;
.
68a
    VIXL_STATIC_ASSERT(sizeof(T) >= sizeof(uintptr_t));
    VIXL_ASSERT((offset >= 0) && (offset <= (cursor_ - buffer_)));
    return reinterpret_cast<T>(address_ + offset);
  }

  template <typename T>
  T GetOffsetWriteAddress(ptrdiff_t offset) const {
.
44a
  void Reset(byte* buffer, byte* address, size_t capacity);
.
wq
PATCHEND
# Modify: dep/vixl/src/aarch64/assembler-aarch64.cc
ed -s 'dep/vixl/src/aarch64/assembler-aarch64.cc' <<'PATCHEND'
128d
127a
      PatchImmLLiteral(writable_ldr, logical_ldr, target);
.
120d
119a
      Instruction* logical_ldr = GetBuffer()->GetOffsetAddress<Instruction*>(offset);
      Instruction* writable_ldr = GetBuffer()->GetOffsetWriteAddress<Instruction*>(offset);
      const Instruction* ldr = writable_ldr;
.
70d
69a
    Instruction* writable_link =
        GetBuffer()->GetOffsetWriteAddress<Instruction*>(*it.Current());
    PatchImmPCOffsetTarget(writable_link, logical_link, GetLabelAddress<Instruction*>(label));
.
68d
67a
    Instruction* logical_link =
.
36a
namespace {
void PatchImmPCOffsetTarget(Instruction* writable, const Instruction* logical, const Instruction* target) {
  if (writable->IsPCRelAddressing()) {
    ptrdiff_t imm21;
    if ((writable->Mask(PCRelAddressingMask) == ADR)) {
      imm21 = target - logical;
    } else {
      VIXL_ASSERT(writable->Mask(PCRelAddressingMask) == ADRP);
      uintptr_t logical_page = reinterpret_cast<uintptr_t>(logical) / kPageSize;
      uintptr_t target_page = reinterpret_cast<uintptr_t>(target) / kPageSize;
      imm21 = target_page - logical_page;
    }

    Instr imm = Assembler::ImmPCRelAddress(static_cast<int32_t>(imm21));
    writable->SetInstructionBits(writable->Mask(~ImmPCRel_mask) | imm);
    return;
  }

  VIXL_ASSERT(((target - logical) & 3) == 0);
  Instr branch_imm = 0;
  uint32_t imm_mask = 0;
  int offset = static_cast<int>((target - logical) >> kInstructionSizeLog2);
  switch (writable->GetBranchType()) {
    case CondBranchType:
      branch_imm = Assembler::ImmCondBranch(offset);
      imm_mask = ImmCondBranch_mask;
      break;
    case UncondBranchType:
      branch_imm = Assembler::ImmUncondBranch(offset);
      imm_mask = ImmUncondBranch_mask;
      break;
    case CompareBranchType:
      branch_imm = Assembler::ImmCmpBranch(offset);
      imm_mask = ImmCmpBranch_mask;
      break;
    case TestBranchType:
      branch_imm = Assembler::ImmTestBranch(offset);
      imm_mask = ImmTestBranch_mask;
      break;
    default:
      VIXL_UNREACHABLE();
  }
  writable->SetInstructionBits(writable->Mask(~imm_mask) | branch_imm);
}

void PatchImmLLiteral(Instruction* writable, const Instruction* logical, const Instruction* source) {
  VIXL_ASSERT(IsWordAligned(source));
  ptrdiff_t offset = (source - logical) >> kLiteralEntrySizeLog2;
  Instr imm = Assembler::ImmLLiteral(static_cast<int>(offset));
  writable->SetInstructionBits(writable->Mask(~ImmLLiteral_mask) | imm);
}
}  // namespace

.
wq
PATCHEND
# Modify: dep/vixl/src/aarch64/macro-assembler-aarch64.cc
ed -s 'dep/vixl/src/aarch64/macro-assembler-aarch64.cc' <<'PATCHEND'
294d
293a
      PatchImmPCOffsetTarget(writable_branch, logical_branch, veneer);
.
288d
287a
      Instruction* logical_branch =
          masm_->GetBuffer()->GetOffsetAddress<Instruction*>(branch_pos);
      Instruction* writable_branch =
          masm_->GetBuffer()->GetOffsetWriteAddress<Instruction*>(branch_pos);
.
225d
224a
      Instruction* link =
          masm_->GetBuffer()->GetOffsetWriteAddress<Instruction*>(link_offset);
.
32a

namespace {
void PatchImmPCOffsetTarget(Instruction* writable, const Instruction* logical, const Instruction* target) {
  if (writable->IsPCRelAddressing()) {
    ptrdiff_t imm21;
    if ((writable->Mask(PCRelAddressingMask) == ADR)) {
      imm21 = target - logical;
    } else {
      VIXL_ASSERT(writable->Mask(PCRelAddressingMask) == ADRP);
      uintptr_t logical_page = reinterpret_cast<uintptr_t>(logical) / kPageSize;
      uintptr_t target_page = reinterpret_cast<uintptr_t>(target) / kPageSize;
      imm21 = target_page - logical_page;
    }

    Instr imm = Assembler::ImmPCRelAddress(static_cast<int32_t>(imm21));
    writable->SetInstructionBits(writable->Mask(~ImmPCRel_mask) | imm);
    return;
  }

  VIXL_ASSERT(((target - logical) & 3) == 0);
  Instr branch_imm = 0;
  uint32_t imm_mask = 0;
  int offset = static_cast<int>((target - logical) >> kInstructionSizeLog2);
  switch (writable->GetBranchType()) {
    case CondBranchType:
      branch_imm = Assembler::ImmCondBranch(offset);
      imm_mask = ImmCondBranch_mask;
      break;
    case UncondBranchType:
      branch_imm = Assembler::ImmUncondBranch(offset);
      imm_mask = ImmUncondBranch_mask;
      break;
    case CompareBranchType:
      branch_imm = Assembler::ImmCmpBranch(offset);
      imm_mask = ImmCmpBranch_mask;
      break;
    case TestBranchType:
      branch_imm = Assembler::ImmTestBranch(offset);
      imm_mask = ImmTestBranch_mask;
      break;
    default:
      VIXL_UNREACHABLE();
  }
  writable->SetInstructionBits(writable->Mask(~imm_mask) | branch_imm);
}
}  // namespace
.
wq
PATCHEND
# Modify: dep/vixl/src/code-buffer-vixl.cc
ed -s 'dep/vixl/src/code-buffer-vixl.cc' <<'PATCHEND'
96a
  address_ = buffer;
  cursor_ = buffer;
  capacity_ = capacity;
  SetClean();
}

void CodeBuffer::Reset(byte* buffer, byte* address, size_t capacity) {
  buffer_ = buffer;
  address_ = address;
.
37a
      address_(reinterpret_cast<byte*>(buffer)),
.
32d
31a
CodeBuffer::CodeBuffer() : buffer_(nullptr), address_(nullptr), cursor_(nullptr), dirty_(false), capacity_(0)
.
wq
PATCHEND
# Modify: src/CMakeLists.txt
ed -s 'src/CMakeLists.txt' <<'PATCHEND'
5s/^/  /
8s/^/  /
8a
  endif()

  if(WIN32)
    add_subdirectory(installer)
    add_subdirectory(uninstaller)
  endif()
.
7d
6a
  if(WIN32 OR APPLE)
.
4a

if(BUILD_LIBRETRO)
  # Propagate __LIBRETRO__ to all targets so #ifdef guards work in core/util code
  target_compile_definitions(common PUBLIC "__LIBRETRO__=1")
  target_compile_definitions(core PUBLIC "__LIBRETRO__=1")
  target_compile_definitions(util PUBLIC "__LIBRETRO__=1")

  if(NOT MSVC)
    target_compile_options(core PRIVATE -ffunction-sections -fdata-sections)
    target_compile_options(util PRIVATE -ffunction-sections -fdata-sections)
    target_compile_options(scmversion PRIVATE -ffunction-sections -fdata-sections)
  endif()

  add_subdirectory(goosestation-libretro)

  if(SWITCH)
    # Static archive — link options applied by the consumer (RetroArch HBL).
  elseif(NOT MSVC AND NOT APPLE)
    target_link_options(goosestation_libretro PRIVATE -Wl,--gc-sections -Wl,--as-needed)
  elseif(APPLE)
    target_link_options(goosestation_libretro PRIVATE -Wl,-dead_strip)
  endif()
else()
.
wq
PATCHEND
# Modify: src/common/CMakeLists.txt
ed -s 'src/common/CMakeLists.txt' <<'PATCHEND'
129a

include("${CMAKE_SOURCE_DIR}/CMakeModules/GooseCommonOverrides.cmake")
.
wq
PATCHEND
# Modify: src/common/align.h
ed -s 'src/common/align.h' <<'PATCHEND'
12s/MSC_VER/WIN32/
95s/MSC_VER/WIN32/
110s/MSC_VER/WIN32/
104a
#endif
.
102a
#if defined(__SWITCH__)
  if (IsPow2(alignment))
    size = (size + alignment - 1) & ~(alignment - 1);
  return aligned_alloc(alignment, size);
#else
.
wq
PATCHEND
# Modify: src/common/assert.cpp
ed -s 'src/common/assert.cpp' <<'PATCHEND'
220d
219a
#endif // !defined(__APPLE__) && (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
4d
3a
#if !defined(__APPLE__) && (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
wq
PATCHEND
# Modify: src/common/crash_handler.cpp
ed -s 'src/common/crash_handler.cpp' <<'PATCHEND'
494d
472d
471a
#elif (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
470a
#endif
.
283a
#if defined(__LIBRETRO__)
bool CrashHandler::Install(CleanupHandler) { return false; }
void CrashHandler::SetWriteDirectory(std::string_view) {}
void CrashHandler::WriteDumpForCaller(std::string_view) {}
void CrashHandler::CrashSignalHandler(int, siginfo_t*, void*) {}
#else // !__LIBRETRO__
.
282d
281a
#elif !defined(__APPLE__) && (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
17d
16a
#include <dbghelp.h>
.
13d
12a
#if defined(_WIN32) && !defined(_MSC_VER)

bool CrashHandler::Install(CleanupHandler) { return false; }
void CrashHandler::SetWriteDirectory(std::string_view) {}
void CrashHandler::WriteDumpForCaller(std::string_view) {}

#elif defined(_WIN32)
.
wq
PATCHEND
# Modify: src/common/dynamic_library.cpp
ed -s 'src/common/dynamic_library.cpp' <<'PATCHEND'
146a
#elif defined(__SWITCH__)
  return nullptr;
.
136a
#elif defined(__SWITCH__)
.
111d
110a
#if defined(__linux__) && !defined(__ANDROID__)
.
101a
#elif defined(__SWITCH__)
  Error::SetStringView(error, "Dynamic loading not supported on Switch");
  return false;
.
19a
#endif
.
18a
#if !defined(__SWITCH__)
.
wq
PATCHEND
# Modify: src/common/fastjmp.h
ed -s 'src/common/fastjmp.h' <<'PATCHEND'
14a
#elif defined(_WIN32) && defined(__GNUC__) && defined(__x86_64__)
  static constexpr std::size_t BUF_SIZE = 512;
.
13d
12a
#if defined(_WIN32) && !defined(__GNUC__) && defined(_M_AMD64)
.
wq
PATCHEND
# Modify: src/common/fifo_queue.h
ed -s 'src/common/fifo_queue.h' <<'PATCHEND'
11s/MSC_VER/WIN32/
232s/MSC_VER/WIN32/
254s/MSC_VER/WIN32/
wq
PATCHEND
# Modify: src/common/file_system.cpp
ed -s 'src/common/file_system.cpp' <<'PATCHEND'
3103a
#elif defined(__SWITCH__)
  return {};
.
2997a
#ifdef __SWITCH__
  if (FileExists(new_path))
    DeleteFile(new_path);
#endif

.
2607d
2606a
#elif (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
1139d
1138a
#endif // __ANDROID__ && !__LIBRETRO__
.
317d
316a
#if !defined(__ANDROID__) || defined(__LIBRETRO__)
.
wq
PATCHEND
# Modify: src/common/gsvector_neon.h
ed -s 'src/common/gsvector_neon.h' <<'PATCHEND'
2694s/f/u/
2701s/f/u/
wq
PATCHEND
# Modify: src/common/heap_array.h
ed -s 'src/common/heap_array.h' <<'PATCHEND'
108s/MSC_VER/WIN32/
130s/MSC_VER/WIN32/
453s/MSC_VER/WIN32/
483s/MSC_VER/WIN32/
wq
PATCHEND
# Modify: src/common/log.cpp
ed -s 'src/common/log.cpp' <<'PATCHEND'
169a
#elif defined(__SWITCH__)
  return false;
.
20a
#elif defined(__SWITCH__)
#include <unistd.h>
.
wq
PATCHEND
# Modify: src/common/log_channels.h
ed -s 'src/common/log_channels.h' <<'PATCHEND'
59a
  X(SkipEngine)                                                                                                        \
  X(SkipTrainer)                                                                                                       \
.
wq
PATCHEND
# Modify: src/common/memmap.cpp
ed -s 'src/common/memmap.cpp' <<'PATCHEND'
18s/P/p/
713a
#endif
.
712a
#if !defined(__ANDROID__)
.
687,688d
661d
660a
#if defined(__ANDROID__) && defined(__LIBRETRO__)
  const int fd = android_memfd_create(is_anonymous ? "" : name, 0);
  if (fd < 0)
  {
    Error::SetErrno(error, "memfd_create() failed: ", errno);
    return nullptr;
  }
#elif defined(__linux__) || defined(__FreeBSD__)
.
656d
655a
#if !defined(__ANDROID__) || defined(__LIBRETRO__)

#if defined(__ANDROID__) && defined(__LIBRETRO__)
#include <sys/syscall.h>
static int android_memfd_create(const char* name, unsigned int flags)
{
  return static_cast<int>(syscall(__NR_memfd_create, name, flags));
}
#endif
.
617a
#ifdef __aarch64__

static thread_local int s_code_write_depth = 0;

void MemMap::BeginCodeWrite()
{
  if ((s_code_write_depth++) == 0)
    pthread_jit_write_protect_np(0);
}

void MemMap::EndCodeWrite()
{
  DebugAssert(s_code_write_depth > 0);
  if ((--s_code_write_depth) == 0)
    pthread_jit_write_protect_np(1);
}

#endif

#elif defined(__SWITCH__)

u32 MemMap::GetRuntimePageSize()
{
  return 0x1000;
}


struct Mirror
{
  void *addr, *source;
  u64 size;
  std::vector<bool> mapping_state;

  u64 FindIslandSize(u64 offset)
  {
    bool start_state = mapping_state[offset >> 12];
    u64 island_size = 0x1000;
    while ((offset + island_size) < size && mapping_state[(offset + island_size) >> 12] == start_state)
      island_size += 0x1000;
    return island_size;
  }
};

struct VMemReservation
{
  void* addr;
  VirtmemReservation* reservation;
};

struct CodeMemoryMapping
{
  u64 heap_memory;
  void* code_memory;
  size_t size;
  void* heap_base;
};

static std::vector<VMemReservation> s_vmem_reservations;
static std::vector<CodeMemoryMapping> s_code_memories;
static std::vector<Mirror> s_mappings;

static bool s_shmem_uses_code_mapping = true;

void MemMap::SetSharedMemoryUsesCodeMapping(bool enabled)
{
  s_shmem_uses_code_mapping = enabled;
}

static void* ReserveVirtmem(size_t size)
{
  void* addr = virtmemFindAslr(size, 0x1000);
  if (!addr)
    return nullptr;
  VirtmemReservation* reservation = virtmemAddReservation(addr, size);
  if (!reservation)
    return nullptr;
  s_vmem_reservations.push_back({addr, reservation});
  return addr;
}

static void FreeVirtmem(void* addr)
{
  for (auto it = s_vmem_reservations.begin(); it != s_vmem_reservations.end(); ++it)
  {
    if (it->addr == addr)
    {
      virtmemRemoveReservation(it->reservation);
      s_vmem_reservations.erase(it);
      return;
    }
  }
}

static u32 ToHOSPermission(PageProtect mode)
{
  switch (mode)
  {
    case PageProtect::ReadOnly:  return Perm_R;
    case PageProtect::ReadWrite: return Perm_Rw;
    case PageProtect::NoAccess:  return Perm_None;
    default:                     return Perm_None;
  }
}

bool MemMap::MemProtect(void* baseaddr, size_t size, PageProtect mode)
{
  DebugAssert((reinterpret_cast<uintptr_t>(baseaddr) & (GetRuntimePageSize() - 1)) == 0);
  DebugAssert((size & (GetRuntimePageSize() - 1)) == 0);

  for (auto& cm : s_code_memories)
  {
    if (reinterpret_cast<u64>(baseaddr) >= reinterpret_cast<u64>(cm.code_memory) &&
        reinterpret_cast<u64>(baseaddr) + size <= reinterpret_cast<u64>(cm.code_memory) + cm.size)
    {
      Result rc = svcSetMemoryPermission(baseaddr, size, ToHOSPermission(mode));
      if (R_FAILED(rc))
      {
        WARNING_LOG("svcSetMemoryPermission({}, {}, 0x{:X}) failed: 0x{:X}", baseaddr, size, static_cast<u32>(mode), rc);
        return false;
      }
      return true;
    }
  }

  for (auto& m : s_mappings)
  {
    if (reinterpret_cast<u64>(baseaddr) >= reinterpret_cast<u64>(m.addr) &&
        reinterpret_cast<u64>(baseaddr) + size <= reinterpret_cast<u64>(m.addr) + m.size)
    {
      u64 offset = reinterpret_cast<u64>(baseaddr) - reinterpret_cast<u64>(m.addr);
      u64 src = reinterpret_cast<u64>(m.source);
      u32 perms = ToHOSPermission(mode);

      while (size > 0)
      {
        u64 island_size = m.FindIslandSize(offset);
        if (island_size > size)
          island_size = size;

        if (mode == PageProtect::ReadWrite)
        {
          if (!m.mapping_state[offset >> 12])
          {
            Result rc = svcMapProcessMemory(reinterpret_cast<void*>(reinterpret_cast<u64>(m.addr) + offset),
              envGetOwnProcessHandle(), src + offset, island_size);
            if (R_FAILED(rc))
            {
              WARNING_LOG("svcMapProcessMemory failed: 0x{:X}", rc);
              return false;
            }
          }
        }
        else
        {
          if (m.mapping_state[offset >> 12])
          {
            Result rc = svcUnmapProcessMemory(reinterpret_cast<void*>(reinterpret_cast<u64>(m.addr) + offset),
              envGetOwnProcessHandle(), src + offset, island_size);
            if (R_FAILED(rc))
            {
              WARNING_LOG("svcUnmapProcessMemory failed: 0x{:X}", rc);
              return false;
            }
          }
        }

        bool original_state = m.mapping_state[offset >> 12];
        for (u64 i = 0; i < island_size >> 12; i++)
          m.mapping_state[(offset >> 12) + i] = (mode == PageProtect::ReadWrite);

        offset += island_size;
        size -= island_size;
      }
      return true;
    }
  }

  Result rc = svcSetMemoryPermission(baseaddr, size, ToHOSPermission(mode));
  if (R_FAILED(rc))
  {
    WARNING_LOG("svcSetMemoryPermission({}, {}, 0x{:X}) failed: 0x{:X}", baseaddr, size, static_cast<u32>(mode), rc);
    return false;
  }
  return true;
}

std::string MemMap::GetFileMappingName(const char* prefix)
{
  return {};
}

void* MemMap::CreateSharedMemory(const char* name, size_t size, Error* error)
{
  void* p = aligned_alloc(0x1000, (size + 0xFFF) & ~size_t(0xFFF));
  if (!p)
  {
    Error::SetStringView(error, "aligned_alloc failed for shared memory backing");
    return nullptr;
  }
  return p;
}

void MemMap::DestroySharedMemory(void* ptr)
{
#if defined(ENABLE_MMAP_FASTMEM)
  for (auto it = s_code_memories.begin(); it != s_code_memories.end();)
  {
    if (it->heap_base == ptr)
    {
      Result result = svcUnmapProcessCodeMemory(envGetOwnProcessHandle(),
        reinterpret_cast<u64>(it->code_memory), it->heap_memory, it->size);
      if (R_FAILED(result))
        WARNING_LOG("svcUnmapProcessCodeMemory failed: 0x{:X}", result);
      it = s_code_memories.erase(it);
    }
    else
    {
      ++it;
    }
  }
#endif
  free(ptr);
}

void MemMap::DeleteSharedMemory(const char* name)
{
}

void* MemMap::MapSharedMemory(void* handle, size_t offset, void* baseaddr, size_t size, PageProtect mode)
{
  if (!handle)
    return nullptr;

#if !defined(ENABLE_MMAP_FASTMEM)
  return static_cast<u8*>(handle) + offset;
#else
  if (!s_shmem_uses_code_mapping)
    return static_cast<u8*>(handle) + offset;

  virtmemLock();

  if (!baseaddr)
  {
    baseaddr = ReserveVirtmem(size);
    if (!baseaddr)
    {
      virtmemUnlock();
      return nullptr;
    }
  }
  virtmemUnlock();

  u64 heap_memory = reinterpret_cast<u64>(handle) + offset;

  for (auto it = s_code_memories.begin(); it != s_code_memories.end(); ++it)
  {
    if (it->heap_memory == reinterpret_cast<u64>(handle) + offset)
    {
      s_mappings.push_back({baseaddr, static_cast<u8*>(it->code_memory), size,
                            std::vector<bool>(size >> 12)});
      MemMap::MemProtect(baseaddr, size, PageProtect::ReadWrite);
      return static_cast<u8*>(baseaddr);
    }
  }

  Result rc = svcMapProcessCodeMemory(envGetOwnProcessHandle(),
    reinterpret_cast<u64>(baseaddr), heap_memory, size);
  if (R_FAILED(rc))
  {
    WARNING_LOG("svcMapProcessCodeMemory failed: 0x{:X}", rc);
    return nullptr;
  }
  rc = svcSetProcessMemoryPermission(envGetOwnProcessHandle(),
    reinterpret_cast<u64>(baseaddr), size, ToHOSPermission(mode));
  if (R_FAILED(rc))
  {
    WARNING_LOG("svcSetProcessMemoryPermission failed: 0x{:X}", rc);
    return nullptr;
  }
  s_code_memories.push_back({heap_memory, baseaddr, size, handle});
  return static_cast<u8*>(baseaddr);
#endif
}

void MemMap::UnmapSharedMemory(void* baseaddr, size_t size)
{
#if !defined(ENABLE_MMAP_FASTMEM)
  return;
#else
  for (auto it = s_code_memories.begin(); it != s_code_memories.end(); ++it)
  {
    if (it->code_memory == baseaddr)
      return; // only unmap when backing memory is destroyed
  }
  for (auto it = s_mappings.begin(); it != s_mappings.end(); ++it)
  {
    if (it->addr == baseaddr)
    {
      MemMap::MemProtect(baseaddr, size, PageProtect::NoAccess);
      s_mappings.erase(it);
      return;
    }
  }
#endif
}

const void* MemMap::GetBaseAddress()
{
  return reinterpret_cast<const void*>(&GetBaseAddress);
}

namespace {
static ::Jit s_switch_jit{};
static bool s_switch_jit_inited = false;
static u8* s_switch_jit_rx = nullptr;
static u8* s_switch_jit_rw = nullptr;
static size_t s_switch_jit_size = 0;
} // namespace

void* MemMap::AllocateJITMemoryAt(const void* addr, size_t size)
{
  if (s_switch_jit_inited)
  {
    ERROR_LOG("Switch JIT already allocated; only single-buffer supported");
    return nullptr;
  }

  Result rc = jitCreate(&s_switch_jit, size);
  if (R_FAILED(rc))
  {
    ERROR_LOG("jitCreate({}) failed: 0x{:X}", size, rc);
    return nullptr;
  }

  void* rx = jitGetRxAddr(&s_switch_jit);
  void* rw = jitGetRwAddr(&s_switch_jit);
  s_switch_jit_inited = true;
  s_switch_jit_rx = static_cast<u8*>(rx);
  s_switch_jit_rw = static_cast<u8*>(rw);
  s_switch_jit_size = size;
  if (rx != rw)
  {
    WARNING_LOG("Switch JIT is dual-mapped (RX={} RW={}); using RW mapping for code emission.", rx, rw);
  }
  else
  {
    INFO_LOG("Switch JIT allocated {} bytes at {} (single-mapped)", size, rx);
  }
  return rx;
}

void MemMap::ReleaseJITMemory(void* ptr, size_t size)
{
  if (!s_switch_jit_inited)
    return;
  jitClose(&s_switch_jit);
  s_switch_jit_inited = false;
  s_switch_jit_rx = nullptr;
  s_switch_jit_rw = nullptr;
  s_switch_jit_size = 0;
}

void* MemMap::GetJITMemoryWritePointer(void* ptr)
{
  if (!s_switch_jit_inited || !ptr || s_switch_jit_rx == s_switch_jit_rw)
    return ptr;

  u8* const uptr = static_cast<u8*>(ptr);
  if (uptr < s_switch_jit_rx || uptr >= (s_switch_jit_rx + s_switch_jit_size))
    return ptr;

  return s_switch_jit_rw + (uptr - s_switch_jit_rx);
}

static int s_code_write_depth = 0;

void MemMap::BeginCodeWrite()
{
  s_code_write_depth++;
}

void MemMap::EndCodeWrite()
{
  DebugAssert(s_code_write_depth > 0);
  s_code_write_depth--;
}

void MemMap::FlushInstructionCache(void* address, size_t size)
{
  armDCacheFlush(GetJITMemoryWritePointer(address), size);
  armICacheInvalidate(address, size);
}

SharedMemoryMappingArea::SharedMemoryMappingArea() = default;

SharedMemoryMappingArea::~SharedMemoryMappingArea()
{
  Destroy();
}

bool SharedMemoryMappingArea::Create(size_t size)
{
  virtmemLock();
  m_base_ptr = reinterpret_cast<u8*>(ReserveVirtmem(size));
  virtmemUnlock();
  return m_base_ptr != nullptr;
}

void SharedMemoryMappingArea::Destroy()
{
  virtmemLock();
  FreeVirtmem(m_base_ptr);
  m_base_ptr = nullptr;
  m_size = 0;
  m_num_pages = 0;
  m_num_mappings = 0;
  virtmemUnlock();
}

u8* SharedMemoryMappingArea::Map(void* file_handle, size_t file_offset, void* map_base, size_t map_size, PageProtect mode)
{
  return static_cast<u8*>(MemMap::MapSharedMemory(file_handle, file_offset, map_base, map_size, mode));
}

bool SharedMemoryMappingArea::Unmap(void* map_base, size_t map_size)
{
  MemMap::UnmapSharedMemory(map_base, map_size);
  return true;
}

.
139a
  }
.
137,138d
136a
  HMODULE mod = nullptr;
  if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&GetBaseAddress), &mod))
  {
.
27a
#elif defined(__SWITCH__)
#include <cerrno>
#include <cstdlib>
#include <unistd.h>
#include <switch.h>

extern "C" {
int posix_memalign(void** memptr, size_t alignment, size_t size)
{
  if (alignment == 0 || (alignment & (alignment - 1)) != 0)
    return EINVAL;
  size_t rounded = (size + alignment - 1) & ~(alignment - 1);
  void* p = aligned_alloc(alignment, rounded);
  if (!p)
    return ENOMEM;
  *memptr = p;
  return 0;
}

int lockf(int /*fd*/, int /*cmd*/, off_t /*len*/)
{
  return 0; // no-op; Switch is single-process for our use
}
}
.
13a
#ifdef __SWITCH__
#include "timer.h"
#endif

.
wq
PATCHEND
# Modify: src/common/memmap.h
ed -s 'src/common/memmap.h' <<'PATCHEND'
83a
#if (!defined(__APPLE__) || !defined(__aarch64__)) && !defined(__SWITCH__)
// clang-format off
ALWAYS_INLINE static void BeginCodeWrite() { }
ALWAYS_INLINE static void EndCodeWrite() { }
// clang-format on
#else
void BeginCodeWrite();
void EndCodeWrite();
#endif
.
73a
#if defined(__SWITCH__)
void* GetJITMemoryWritePointer(void* ptr);

void SetSharedMemoryUsesCodeMapping(bool enabled);
#endif

ALWAYS_INLINE static void SetSharedMemoryCodeMapping(bool enabled)
{
#if defined(__SWITCH__)
  SetSharedMemoryUsesCodeMapping(enabled);
#endif
}

ALWAYS_INLINE static void* GetJITWritePointer(void* ptr)
{
#if defined(__SWITCH__)
  return GetJITMemoryWritePointer(ptr);
#else
  return ptr;
#endif
}

.
33a
};

#elif defined(__SWITCH__)

enum class PageProtect : u32
{
  NoAccess = 0,
  ReadOnly = 1,
  ReadWrite = 1 | 2,
  ReadExecute = 1 | 4,
  ReadWriteExecute = 1 | 2 | 4,
.
wq
PATCHEND
# Modify: src/common/platform_strings.h
ed -s 'src/common/platform_strings.h' <<'PATCHEND'
24a
#elifdef __ANDROID__
#define TARGET_OS_STR "Android"
#elifdef __SWITCH__
#define TARGET_OS_STR "Switch"
.
wq
PATCHEND
# Modify: src/common/platform_strings.h (FreeBSD)
ed -s 'src/common/platform_strings.h' <<'PATCHEND'
?^#error Unknown OS\.?-1i
#elifdef __FreeBSD__
#define TARGET_OS_STR "FreeBSD"
.
wq
PATCHEND
# Modify: src/common/threading.cpp
ed -s 'src/common/threading.cpp' <<'PATCHEND'
996a
#elif defined(__SWITCH__)
  (void)name;
.
990a
#elif defined(_WIN32)
  (void)name;
.
950a
#elif defined(__SWITCH__)
  u64 core_mask = 0;
  if (R_SUCCEEDED(svcGetInfo(&core_mask, InfoType_CoreMask, CUR_PROCESS_HANDLE, 0)) && core_mask != 0)
    return static_cast<uint32_t>(std::popcount(core_mask));
  else
    return 1;
.
893a
#elif defined(__SWITCH__)
  return 0;
.
312a
#elif defined(__SWITCH__)
  {
    clockid_t cid;
    if (m_native_handle &&
        pthread_getcpuclockid((pthread_t)m_native_handle, &cid) == 0)
    {
      struct timespec ts;
      if (clock_gettime(cid, &ts) == 0)
        return static_cast<u64>(ts.tv_sec) * 1000000ULL + static_cast<u64>(ts.tv_nsec) / 1000ULL;
    }
  }
  return 0;
.
48a
#elif defined(__SWITCH__)
#include <bit>
extern "C" {
#include <switch/kernel/svc.h>
#include <switch/result.h>
}
.
13a

#include <time.h>
.
wq
PATCHEND
# Modify: src/common/threading.h
ed -s 'src/common/threading.h' <<'PATCHEND'
315a
#elif defined(__ANDROID__)
  static constexpr u32 NATIVE_STORAGE_SIZE = (sizeof(void*) == 8) ? 16 : 4;
#elif defined(__SWITCH__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 12;
.
288a
  static constexpr u32 NATIVE_STORAGE_ALIGNMENT = 8;
#elif defined(__ANDROID__)
  static constexpr u32 NATIVE_STORAGE_SIZE = (sizeof(void*) == 8) ? 48 : 4;
  static constexpr u32 NATIVE_STORAGE_ALIGNMENT = alignof(void*);
#elif defined(__SWITCH__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 16;
.
287d
286a
#elif defined(__APPLE__) || (defined(__linux__) && !defined(__ANDROID__))
.
206a
#elif defined(__SWITCH__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 16;
.
155a
#elif defined(__ANDROID__)
  static constexpr u32 NATIVE_STORAGE_SIZE = (sizeof(void*) == 8) ? 40 : 4;
#elif defined(__SWITCH__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 12;
.
wq
PATCHEND
# Modify: src/common/threading.h (FreeBSD)
ed -s 'src/common/threading.h' <<'PATCHEND'
?^#error Unsupported platform\.?-1i
#elif defined(__FreeBSD__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 16;
.
?^#error Unsupported platform\.?-1i
#elif defined(__FreeBSD__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 8;
  static constexpr u32 NATIVE_STORAGE_ALIGNMENT = 8;
.
?^#error Unsupported platform\.?-1i
#elif defined(__FreeBSD__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 8;
.
?^#error Unsupported platform\.?-1i
#elif defined(__FreeBSD__)
  static constexpr u32 NATIVE_STORAGE_SIZE = 8;
.
wq
PATCHEND
# Modify: src/common/threading.cpp (FreeBSD)
ed -s 'src/common/threading.cpp' <<'PATCHEND'
/^u32 Threading::GetProcessorCount()/;/^}/s/^#elif defined(__linux__)$/#elif defined(__linux__) || defined(__FreeBSD__)/
1i
#ifdef __FreeBSD__
#include <unistd.h>
#endif
.
wq
PATCHEND
# Modify: src/common/time_helpers.h
ed -s 'src/common/time_helpers.h' <<'PATCHEND'
15s/MSC_VER/WIN32/
wq
PATCHEND
# Modify: src/common/timer.cpp
ed -s 'src/common/timer.cpp' <<'PATCHEND'
223d
222a
#if defined(__APPLE__) || defined(__SWITCH__)
.
wq
PATCHEND
# Modify: src/core/CMakeLists.txt
ed -s 'src/core/CMakeLists.txt' <<'PATCHEND'
245a

include("${CMAKE_SOURCE_DIR}/CMakeModules/GooseCoreOverrides.cmake")
.
wq
PATCHEND
# Modify: src/core/achievements.h
ed -s 'src/core/achievements.h' <<'PATCHEND'
251a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "achievements_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/achievements_libretro.h
cat > 'src/core/achievements_libretro.h' <<'PATCHEND'
#pragma once

#include "common/small_string.h"
#include "common/types.h"
#include <mutex>
#include <string>
#include <string_view>
#include <optional>
#include <array>


class CDImage;
struct Settings;
class StateWrapper;

namespace Achievements {

inline constexpr size_t GAME_HASH_LENGTH = 16;
using GameHash = std::array<u8, GAME_HASH_LENGTH>;

inline bool IsHardcoreModeActive() { return false; }
inline bool IsActive() { return false; }
inline void ProcessStartup() {}
inline void Initialize() {}
inline void IdleUpdate() {}
inline void UpdateSettings(const Settings&) {}
inline void FrameUpdate() {}
inline void OnSystemStarting(bool) {}
inline void OnSystemStarted() {}
inline void OnSystemReset() {}
inline void OnSystemDestroyed() {}
inline void SetGameHash(const std::optional<GameHash>&) {}
inline std::optional<GameHash> GetGameHash() { return std::nullopt; }
inline TinyString GameHashToString(const std::optional<GameHash>&) { return {}; }
inline void DisableHardcoreMode(bool, bool = false) {}
inline u32 GetGameID() { return 0; }
inline bool HasRichPresence() { return false; }
inline void Shutdown() {}
inline std::string GetRichPresenceString() { return {}; }
inline const std::string& GetGameIconURL() { static const std::string s; return s; }
inline const std::string& GetGameTitle() { static const std::string s; return s; }
inline const char* GetLoggedInUserName() { return ""; }
inline const std::string& GetLoggedInUserBadgePath() { static const std::string s; return s; }
inline std::string GetProfileURL(std::string_view) { return {}; }
inline std::string GetGameBadgeURL(u32) { return {}; }
inline u32 GetPauseThrottleFrames() { return 0; }
inline bool DoState(StateWrapper&) { return true; }

inline std::unique_lock<std::mutex> GetLock() { return {}; }

using ConfirmHardcoreModeDisableCallback = std::function<void(bool)>;
inline void ConfirmHardcoreModeDisableAsync(std::string_view, ConfirmHardcoreModeDisableCallback cb) { if (cb) cb(true); }

enum class LoginRequestReason : u8
{
  UserInitiated,
  TokenInvalid,
};

} // namespace Achievements

namespace Host {
inline void OnAchievementsLoginRequested(Achievements::LoginRequestReason reason) {}
inline void OnAchievementsLoginSuccess(const char* display_name, u32 points, u32 sc_points, u32 unread_messages) {}
inline void OnAchievementsActiveChanged(bool active) {}
inline void OnAchievementsHardcoreModeChanged(bool enabled) {}
inline void OnRAIntegrationMenuChanged() {}
} // namespace Host
PATCHEND
# Modify: src/core/analog_controller.cpp
ed -s 'src/core/analog_controller.cpp' <<'PATCHEND'
368a
    if (s_vibration_callback)
      s_vibration_callback(m_index, motor, hvalue);
.
wq
PATCHEND
# Modify: src/core/analog_controller.h
ed -s 'src/core/analog_controller.h' <<'PATCHEND'
81a

  bool IsAnalogModeEnabled() const { return m_analog_mode; }
  void ToggleAnalogMode() { ProcessAnalogModeToggle(); }
.
wq
PATCHEND
# Modify: src/core/bios.cpp
ed -s 'src/core/bios.cpp' <<'PATCHEND'
212s/^/  /
234s/WARNING/DEV/
414s/WARNING/DEV/
468d
467a
    if (fd.Size != BIOS_SIZE && fd.Size != BIOS_SIZE_HALF && fd.Size != BIOS_SIZE_PS2 && fd.Size != BIOS_SIZE_PS3)
.
421a

    if (!found_image->info && !HasPS1BIOSSignature(found_image->data))
    {
      DEV_LOG("Skipping '{}': not a PS1 BIOS image", fd.FileName.c_str());
      continue;
    }
.
412d
411a
    if (fd.Size != BIOS_SIZE && fd.Size != BIOS_SIZE_HALF && fd.Size != BIOS_SIZE_PS2 && fd.Size != BIOS_SIZE_PS3)
.
212a
    std::memcpy(ret->data.data() + BIOS_SIZE_HALF, ret->data.data(), BIOS_SIZE_HALF);
  }
  else
  {
    ret->data.resize(BIOS_SIZE);
  }
.
211a
  if (ret->data.size() == BIOS_SIZE_HALF)
  {
.
204d
203a
  if (!data.has_value() || data->size() < BIOS_SIZE_HALF)
.
194d
193a
  if (size != BIOS_SIZE && size != BIOS_SIZE_HALF && size != BIOS_SIZE_PS2 && size != BIOS_SIZE_PS3)
.
147a

static constexpr std::string_view s_ps1_bios_signatures[] = {"Sony Computer Entertainment Inc.", "nocash"};
static constexpr u32 s_ps1_bios_signature_offset = 0x108;

static bool HasPS1BIOSSignature(std::span<const u8> image)
{
  for (const std::string_view signature : s_ps1_bios_signatures)
  {
    if (image.size() >= (s_ps1_bios_signature_offset + signature.size()) &&
        std::memcmp(&image[s_ps1_bios_signature_offset], signature.data(), signature.size()) == 0)
    {
      return true;
    }
  }

  return false;
}
.
138a
  {"PSX-XBOO (nocash PSX BIOS)", nullptr, nullptr, ConsoleRegion::Auto, false, ImageInfo::FastBootPatch::Unsupported, 200, MakeHashFromString("fa20b6f2cf54b6825209d6b40ec91c15")},
  {"PSX-XBOO (nocash PSX BIOS, 256K)", nullptr, nullptr, ConsoleRegion::Auto, false, ImageInfo::FastBootPatch::Unsupported, 200, MakeHashFromString("6d2d7d64d5a6a9dfe86b514f10046313")},
  {"PSP, SCPH-1000R (v4.5 05-25-00 J)", "4.5", "psxonpsp660.bin", ConsoleRegion::Auto, false, ImageInfo::FastBootPatch::Unsupported, 150, MakeHashFromString("c53ca5908936d412331790f4426c6c33")},
  {"PS3 (v5.0 06-23-03 A)", "5.0", "ps1_rom.bin", ConsoleRegion::Auto, false, ImageInfo::FastBootPatch::Unsupported, 150, MakeHashFromString("c02a6fbb1b27359f84e92fae8bc21316")},
  {"PS3 (v5.0 06-23-03 A)", "5.0", "ps1_rom.bin", ConsoleRegion::Auto, false, ImageInfo::FastBootPatch::Unsupported, 150, MakeHashFromString("81bbe60ba7a3d1cea1d48c14cbcc647b")},
.
wq
PATCHEND
# Modify: src/core/bios.h
ed -s 'src/core/bios.h' <<'PATCHEND'
24a
  BIOS_SIZE_HALF = 0x40000,
.
wq
PATCHEND
# Modify: src/core/bus.cpp
ed -s 'src/core/bus.cpp' <<'PATCHEND'
533d
532a
  // Return nullptr for I/O pages so the recompiler can use a cbz (compare-
  // and-branch-on-zero) check instead of relying on a page fault. On slow
  // ARM CPUs, a cbz+fallback is orders of magnitude cheaper than a kernel
  // exception roundtrip.
  return ram_ptr ? (ram_ptr - address) : nullptr;
.
52,53d
51a
__declspec(dllexport) uintptr_t RAM;
__declspec(dllexport) u32 RAM_SIZE, RAM_MASK;
.
wq
PATCHEND
# Modify: src/core/cdrom.cpp
ed -s 'src/core/cdrom.cpp' <<'PATCHEND'
1082s/FullscreenUI::LoadingScreen//
4405a

#endif
.
4108a
#ifdef __LIBRETRO__
  return;
#else

.
953a
bool CDROM::IsPureDataLoadActive()
{
  if (s_state.mode.cdda || s_state.mode.xa_enable)
    return false;

  switch (s_state.drive_state)
  {
    case DriveState::Reading:
    case DriveState::SeekingLogical:
    case DriveState::SeekingPhysical:
    case DriveState::SeekingImplicit:
    case DriveState::SpinningUp:
    case DriveState::ChangingSpeedOrTOCRead:
      return true;
    default:
      return false;
  }
}

const char* CDROM::GetDriveStateName()
{
  switch (s_state.drive_state)
  {
    case DriveState::Idle:                     return "Idle";
    case DriveState::ShellOpening:             return "ShellOpening";
    case DriveState::SeekingPhysical:          return "SeekingPhysical";
    case DriveState::SeekingLogical:           return "SeekingLogical";
    case DriveState::Reading:                  return "Reading";
    case DriveState::Playing:                  return "Playing";
    case DriveState::ChangingSession:          return "ChangingSession";
    case DriveState::SpinningUp:               return "SpinningUp";
    case DriveState::SeekingImplicit:          return "SeekingImplicit";
    case DriveState::ChangingSpeedOrTOCRead:   return "ChangingSpeedOrTOCRead";
    default:                                   return "?";
  }
}

.
39a
#endif
.
38a
#ifndef __LIBRETRO__
.
9d
8a

#include "common/progress_callback.h"
.
wq
PATCHEND
# Modify: src/core/cdrom.h
ed -s 'src/core/cdrom.h' <<'PATCHEND'
24a

bool IsPureDataLoadActive();
const char* GetDriveStateName();

.
wq
PATCHEND
# Modify: src/core/cheats.cpp
ed -s 'src/core/cheats.cpp' <<'PATCHEND'
4763a

void Cheats::SetLibretroCheat(unsigned index, bool enabled, const char* code_string)
{
  std::string body;
  std::string_view remaining(code_string);
  bool need_space = false;
  while (!remaining.empty())
  {
    const auto pos = remaining.find('+');
    const std::string_view token = remaining.substr(0, pos);
    remaining = (pos != std::string_view::npos) ? remaining.substr(pos + 1) : std::string_view();

    if (!token.empty())
    {
      if (need_space)
        body += ' ';
      else if (!body.empty())
        body += '\n';
      body += token;
      need_space = !need_space;
    }
  }

  CodeMetadata metadata;
  metadata.name = fmt::format("Libretro Cheat {}", index);
  metadata.type = CodeType::Gameshark;
  metadata.activation = CodeActivation::EndFrame;
  metadata.has_options = false;
  metadata.disable_widescreen_rendering = false;
  metadata.enable_8mb_ram = false;
  metadata.disallow_for_achievements = false;

  Error error;
  std::unique_ptr<CheatCode> parsed = ParseCode(std::move(metadata), body, &error);
  if (!parsed)
  {
    WARNING_LOG("Failed to parse libretro cheat {}: {}", index, error.GetDescription());
    return;
  }

  INFO_LOG("Libretro cheat {} {}", index, enabled ? "enabled" : "disabled");
  s_locals.libretro_cheats[index] = {std::move(parsed), enabled};
}

void Cheats::ClearLibretroCheats()
{
  if (!s_locals.libretro_cheats.empty())
  {
    INFO_LOG("Clearing {} libretro cheats", s_locals.libretro_cheats.size());
    s_locals.libretro_cheats.clear();
  }
}
.
1227a
  }
  for (const auto& [index, cheat] : s_locals.libretro_cheats)
  {
    if (cheat.enabled && cheat.code->HasRestorableOnDisableEffects())
      cheat.code->Apply();
.
1195a
  for (const auto& [index, cheat] : s_locals.libretro_cheats)
  {
    if (cheat.enabled)
      cheat.code->ApplyOnDisable(&ret);
  }
.
1188a

  for (const auto& [index, cheat] : s_locals.libretro_cheats)
  {
    if (cheat.enabled)
      cheat.code->Apply();
  }
.
1056a
  s_locals.libretro_cheats.clear();
.
235a

  struct LibretroCheat
  {
    std::unique_ptr<CheatCode> code;
    bool enabled;
  };
  std::map<unsigned, LibretroCheat> libretro_cheats;
.
166a
#else
  ALWAYS_INLINE bool IsOpen() const { return false; }
  bool Open(bool) { return false; }
  std::optional<std::string> ReadFile(const char*) const { return std::nullopt; }
  void Close() {}
#endif
.
108a
#ifndef __LIBRETRO__
.
30a

#include <algorithm>
#include <map>
.
19a
#endif
.
18a
#ifndef __LIBRETRO__
.
16a
#endif
.
15a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/cheats.h
ed -s 'src/core/cheats.h' <<'PATCHEND'
203a
void SetLibretroCheat(unsigned index, bool enabled, const char* code);
void ClearLibretroCheats();

.
wq
PATCHEND
# Modify: src/core/controller.h
ed -s 'src/core/controller.h' <<'PATCHEND'
127a
  using VibrationCallback = void (*)(u32 pad_index, u32 motor, float intensity);
  static inline VibrationCallback s_vibration_callback = nullptr;

.
wq
PATCHEND
# Modify: src/core/core.cpp
ed -s 'src/core/core.cpp' <<'PATCHEND'
780d
779a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
718d
717a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
341a
#endif
.
340a
#ifndef __LIBRETRO__
.
51d
50a
#include <shlobj.h>
.
wq
PATCHEND
# Modify: src/core/cpu_code_cache.cpp
ed -s 'src/core/cpu_code_cache.cpp' <<'PATCHEND'
1867d
1866a
  // Track the faulting guest PC so future compilations skip fastmem for this
  // site. The backpatched instruction (now a jump to the slow-path thunk) stays
  // in place — no block invalidation needed. The block keeps running.
.
1851,1864d
1836a
  }
.
1835a
  {
    WARNING_LOG("HandleFastmemException: no backpatch info for PC={} (fault={})", exception_pc, fault_address);
.
1833a
  // Backpatch keys are RX/logical addresses on all platforms. On Switch with
  // dual-mapped JIT, vixl's CodeBuffer is reset with the RX address so cursor
  // queries (which become AddLoadStoreInfo's key) match the kernel-reported
  // exception_pc — no translation needed at lookup time.
.
1573d
1572a
      std::memset(MemMap::GetJITWritePointer(s_locals.far_code_ptr), 0, s_locals.far_code_used);
.
1567d
1566a
      std::memset(MemMap::GetJITWritePointer(s_locals.code_ptr), 0, s_locals.code_used);
.
1472a
  // Flush dcache/icache for the new code range before linking it into the LUT.
  // Required now that EndCodeWrite no longer does a global jitTransition* flush.
  MemMap::FlushInstructionCache(const_cast<void*>(block->host_code), block->host_code_size);
.
701a
#endif
.
699a
#ifdef __SWITCH__
  // AliasCode mirrors on Switch only support R+W or R+X — there is no cheap
  // RO state. WriteProtect SMC would need to unmap+remap the mirror per
  // transition, which is incompatible with mixed code+data pages.
  return PageProtectionMode::ManualCheck;
#else
.
239a
  PageFaultHandler::Uninstall();
.
63d
62a
static constexpr u32 RECOMPILER_FAR_CODE_CACHE_SIZE = 8 * 1024 * 1024;
#elif defined(__SWITCH__)
static constexpr u32 RECOMPILER_CODE_CACHE_SIZE = 32 * 1024 * 1024;
static constexpr u32 RECOMPILER_FAR_CODE_CACHE_SIZE = 16 * 1024 * 1024;
.
wq
PATCHEND
# Modify: src/core/cpu_core.cpp
ed -s 'src/core/cpu_core.cpp' <<'PATCHEND'
439a
#endif
.
430d
427d
424,425d
421a
#ifndef __LIBRETRO__
.
12a
#endif
.
11a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/cpu_pgxp.cpp
ed -s 'src/core/cpu_pgxp.cpp' <<'PATCHEND'
214s/^                  //
232,234d
215,216d
213d
212a
  return sizeof(g_state.pgxp_gpr) + sizeof(g_state.pgxp_cop0) + sizeof(g_state.pgxp_gte) +
.
206d
205a
  return (g_settings.gpu_pgxp_enable && (g_settings.IsRunaheadEnabled() || s_force_save_pgxp_state));
.
201a
namespace {
bool s_force_save_pgxp_state = false;
}

void CPU::PGXP::SetForceSavePGXPState(bool force)
{
  s_force_save_pgxp_state = force;
}

.
wq
PATCHEND
# Modify: src/core/cpu_pgxp.h
ed -s 'src/core/cpu_pgxp.h' <<'PATCHEND'
15a

void SetForceSavePGXPState(bool force);
.
wq
PATCHEND
truncate -s -1 'src/core/cpu_pgxp.h'
# Modify: src/core/cpu_recompiler_arm64.cpp
ed -s 'src/core/cpu_recompiler_arm64.cpp' <<'PATCHEND'
1816s/const //2
2676d
2675a
  Assembler arm_asm;
  arm_asm.GetBuffer()->Reset(static_cast<u8*>(MemMap::GetJITWritePointer(thunk_code)), static_cast<u8*>(thunk_code),
                             thunk_space);
.
2275,2277d
2274a
  const std::optional<Register> addr_reg =
    g_settings.gpu_pgxp_enable ? std::optional<Register>(WRegister(AllocateTempHostReg(HR_CALLEE_SAVED))) :
                                 std::optional<Register>();
.
2188,2190d
2187a
  const std::optional<Register> addr_reg =
    g_settings.gpu_pgxp_enable ? std::optional<Register>(WRegister(AllocateTempHostReg(HR_CALLEE_SAVED))) :
                                 std::optional<Register>();
.
2063,2065d
2062a
  const std::optional<Register> addr_reg =
    g_settings.gpu_pgxp_enable ? std::optional<Register>(WRegister(AllocateTempHostReg(HR_CALLEE_SAVED))) :
                                 std::optional<Register>();
.
2002a

    if (g_settings.cpu_fastmem_mode == CPUFastmemMode::LUT)
    {
      armAsm->b(&done);
      armAsm->bind(&slow_path);

      if (addr_reg.GetCode() != RWARG1.GetCode())
        armAsm->mov(RWARG1, addr_reg);
      if (value_reg.GetCode() != RWARG2.GetCode())
        armAsm->mov(RWARG2, value_reg);

      const bool checked = g_settings.cpu_recompiler_memory_exceptions;
      switch (size)
      {
        case MemoryAccessSize::Byte:
          EmitCall(checked ? reinterpret_cast<const void*>(&CPU::RecompilerThunks::WriteMemoryByte) :
                             reinterpret_cast<const void*>(&CPU::RecompilerThunks::UncheckedWriteMemoryByte));
          break;
        case MemoryAccessSize::HalfWord:
          EmitCall(checked ? reinterpret_cast<const void*>(&CPU::RecompilerThunks::WriteMemoryHalfWord) :
                             reinterpret_cast<const void*>(&CPU::RecompilerThunks::UncheckedWriteMemoryHalfWord));
          break;
        case MemoryAccessSize::Word:
          EmitCall(checked ? reinterpret_cast<const void*>(&CPU::RecompilerThunks::WriteMemoryWord) :
                             reinterpret_cast<const void*>(&CPU::RecompilerThunks::UncheckedWriteMemoryWord));
          break;
      }

      DebugAssert(!checked);
      armAsm->bind(&done);
    }

.
1982a
      armAsm->cbz(RXARG3, &slow_path);
.
1977a
    Label slow_path, done;

.
1891a

    if (g_settings.cpu_fastmem_mode == CPUFastmemMode::LUT)
    {
      armAsm->b(&done);
      armAsm->bind(&slow_path);

      if (addr_reg.GetCode() != RWARG1.GetCode())
        armAsm->mov(RWARG1, addr_reg);

      const bool checked = g_settings.cpu_recompiler_memory_exceptions;
      switch (size)
      {
        case MemoryAccessSize::Byte:
          EmitCall(checked ? reinterpret_cast<const void*>(&CPU::RecompilerThunks::ReadMemoryByte) :
                             reinterpret_cast<const void*>(&CPU::RecompilerThunks::UncheckedReadMemoryByte));
          break;
        case MemoryAccessSize::HalfWord:
          EmitCall(checked ? reinterpret_cast<const void*>(&CPU::RecompilerThunks::ReadMemoryHalfWord) :
                             reinterpret_cast<const void*>(&CPU::RecompilerThunks::UncheckedReadMemoryHalfWord));
          break;
        case MemoryAccessSize::Word:
          EmitCall(checked ? reinterpret_cast<const void*>(&CPU::RecompilerThunks::ReadMemoryWord) :
                             reinterpret_cast<const void*>(&CPU::RecompilerThunks::UncheckedReadMemoryWord));
          break;
      }

      DebugAssert(!checked);
      if (dst.GetCode() != RWRET.GetCode())
        armAsm->mov(dst, RWRET);

      armAsm->bind(&done);
    }

.
1870a
      armAsm->cbz(RXARG3, &slow_path);
.
1864a
    Label slow_path, done;
.
567,568d
566a
  m_emitter.GetBuffer()->Reset(static_cast<u8*>(MemMap::GetJITWritePointer(code_buffer)), code_buffer,
                               code_buffer_space);
  m_far_emitter.GetBuffer()->Reset(static_cast<u8*>(MemMap::GetJITWritePointer(far_code_buffer)), far_code_buffer,
                                   far_code_space);
.
546d
545a
  std::memset(MemMap::GetJITWritePointer(dst), padding_value, size);
.
448d
447a
  Assembler actual_asm;
  actual_asm.GetBuffer()->Reset(static_cast<u8*>(MemMap::GetJITWritePointer(code)), static_cast<u8*>(code), code_size);
.
437d
436a
  std::memcpy(MemMap::GetJITWritePointer(code), &new_code, sizeof(new_code));
.
373d
372a
  vixl::aarch64::Assembler armAsm;
  armAsm.GetBuffer()->Reset(static_cast<u8*>(MemMap::GetJITWritePointer(start)), start, TRAMPOLINE_AREA_SIZE - offset);
.
wq
PATCHEND
# Modify: src/core/cpu_recompiler_arm64.h
ed -s 'src/core/cpu_recompiler_arm64.h' <<'PATCHEND'
102s/const //2
wq
PATCHEND
# Modify: src/core/dma.cpp
ed -s 'src/core/dma.cpp' <<'PATCHEND'
1061a

#endif
.
996a
#ifdef __LIBRETRO__
  return;
#else

.
11a
#endif
.
10a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/fullscreenui.h
ed -s 'src/core/fullscreenui.h' <<'PATCHEND'
116a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "fullscreenui_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/fullscreenui_libretro.h
cat > 'src/core/fullscreenui_libretro.h' <<'PATCHEND'
#pragma once

#include "common/types.h"

class GPUTexture;
class GPUPipeline;
struct GPUSettings;

namespace FullscreenUI {

inline void Initialize() {}
inline bool IsInitialized() { return false; }
inline bool HasActiveWindow() { return false; }
inline void CheckForConfigChanges(const GPUSettings&) {}
inline void OnSystemStarting() {}
inline void OnSystemPaused() {}
inline void OnSystemResumed() {}
inline void OnSystemDestroyed() {}
inline void Shutdown() {}
inline void DestroyGPUResources() {}
inline void Render() {}
inline void RenderOverlays() {}
inline void DrawAchievementsOverlays() {}
inline void UploadAsyncTextures() {}
inline float GetBackgroundAlpha() { return 0.0f; }
inline bool IsTransitionActive() { return false; }
inline GPUTexture* GetTransitionRenderTexture() { return nullptr; }
inline GPUTexture* GetBlurRenderTexture() { return nullptr; }
inline GPUPipeline* GetPresentCopyPipeline() { return nullptr; }
inline void RenderTransitionBlend(GPUTexture*, float) {}
inline void RenderBlur(GPUTexture*, float) {}

} // namespace FullscreenUI

namespace Host {
inline void RequestExitApplication(bool allow_confirm) {}
inline void RequestExitBigPicture() {}
inline const char* GetDefaultFullscreenUITheme() { return ""; }
} // namespace Host
PATCHEND
# Modify: src/core/fullscreenui_settings.cpp
ed -s 'src/core/fullscreenui_settings.cpp' <<'PATCHEND'
3424s/1/2/2
wq
PATCHEND
# Modify: src/core/game_database.cpp
ed -s 'src/core/game_database.cpp' <<'PATCHEND'
1651a
#elif defined(__SWITCH__)
          {
            const int y = parsed_time.tm_year + 1900 - (parsed_time.tm_mon < 2 ? 1 : 0);
            const int era = (y >= 0 ? y : y - 399) / 400;
            const unsigned yoe = static_cast<unsigned>(y - era * 400);
            const unsigned m = static_cast<unsigned>(parsed_time.tm_mon + 1);
            const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + static_cast<unsigned>(parsed_time.tm_mday) - 1;
            const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
            const s64 days = static_cast<s64>(era) * 146097 + static_cast<s64>(doe) - 719468;
            entry->release_date = days * 86400 + parsed_time.tm_hour * 3600 + parsed_time.tm_min * 60 + parsed_time.tm_sec;
          }
.
1488a
#endif
.
1486a
#ifdef __LIBRETRO__
  std::optional<DynamicHeapArray<u8>> disc_set_data = Host::ReadResourceFile(DISCSETS_YAML_FILENAME, &error);
#else
.
1480a
#endif
.
1478a
#ifdef __LIBRETRO__
  std::optional<DynamicHeapArray<u8>> gamedb_data = Host::ReadResourceFile(GAMEDB_YAML_FILENAME, &error);
#else
.
1228a
#endif
.
1220a
#ifdef __LIBRETRO__
  const std::optional<std::time_t> timestamp = Host::GetResourceFileTimestamp(name);
  if (!timestamp.has_value())
  {
    ERROR_LOG("Failed to stat resource file '{}'", name);
    return 0;
  }

  return static_cast<u64>(timestamp.value());
#else
.
1040a
#endif
.
1019a
#ifdef __LIBRETRO__
      ControllerType fallback = ControllerType::None;
      if (supported_controllers & BIT_FOR(ControllerType::DigitalController))
        fallback = ControllerType::DigitalController;
      else if (supported_controllers & BIT_FOR(ControllerType::AnalogController))
        fallback = ControllerType::AnalogController;

      if (fallback != ControllerType::None)
      {
        s_controller_fallbacks[s_num_controller_fallbacks++] = {i, ctype, fallback};
        INFO_LOG("GameDB: Port {} controller {} not supported, falling back to {}.", i + 1u,
                 Controller::GetControllerInfo(ctype).GetDisplayName(),
                 Controller::GetControllerInfo(fallback).GetDisplayName());
        settings.controller_types[i] = fallback;
      }
#else
.
1003a
#ifdef __LIBRETRO__
    ClearControllerFallbacks();
#endif

.
41a

#ifdef __LIBRETRO__
static GameDatabase::ControllerFallbackRecord s_controller_fallbacks[NUM_CONTROLLER_AND_CARD_PORTS];
static u32 s_num_controller_fallbacks = 0;

const GameDatabase::ControllerFallbackRecord* GameDatabase::GetControllerFallbacks(u32& out_count)
{
  out_count = s_num_controller_fallbacks;
  return s_controller_fallbacks;
}

void GameDatabase::ClearControllerFallbacks()
{
  s_num_controller_fallbacks = 0;
}
#endif
.
38a
#else
#define ICON_EMOJI_WARNING ""
#define ICON_EMOJI_INFORMATION ""
#endif
.
36a
#ifndef __LIBRETRO__
.
11a
#endif
.
10a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/game_database.h
ed -s 'src/core/game_database.h' <<'PATCHEND'
242a
#ifdef __LIBRETRO__
struct ControllerFallbackRecord
{
  u32 port;
  ControllerType original_type;
  ControllerType fallback_type;
};

const ControllerFallbackRecord* GetControllerFallbacks(u32& out_count);
void ClearControllerFallbacks();
#endif

.
wq
PATCHEND
# Modify: src/core/game_list.h
ed -s 'src/core/game_list.h' <<'PATCHEND'
258a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "game_list_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/game_list_libretro.h
cat > 'src/core/game_list_libretro.h' <<'PATCHEND'
#pragma once

#include "types.h"
#include "game_database.h"

#include <array>
#include <mutex>
#include <optional>
#include <span>
#include <string>
#include <string_view>

class CDImage;

namespace GameList {

inline constexpr const char* CONFIG_SECTION_NAME = "GameList";
inline constexpr const char* UI_SECTION_NAME = "UI";
inline constexpr const char* SETTING_KEY_LOCALIZED_TITLES = "GameListShowLocalizedTitles";
inline constexpr bool DEFAULT_LOCALIZED_TITLES = true;

enum class EntryType : u8
{
  Disc,
  PSExe,
  Playlist,
  PSF,
  Count,
};

struct Entry
{
  EntryType type = EntryType::Disc;
  DiscRegion region = DiscRegion::Other;
  std::string path;
  std::string serial;
  std::string title;
  u64 hash = 0;
  bool has_custom_title = false;
  bool has_custom_serial = false;
  bool is_runtime_populated = false;
  u32 achievements_game_id = 0;
  std::array<u8, 16> achievements_hash = {};
  const struct GameDatabase::Entry* dbentry = nullptr;
};

inline std::unique_lock<std::mutex> GetLock() { return {}; }
inline const Entry* GetEntryForPath(const std::string& ) { return nullptr; }
inline const Entry* GetEntryBySerial(std::string_view) { return nullptr; }
inline std::optional<DiscRegion> GetCustomRegionForPath(const std::string&) { return std::nullopt; }
inline bool ShouldShowLocalizedTitles() { return false; }
inline bool CanEditGameSettingsForPath(const std::string&, const std::string& = {}) { return false; }
inline void AddPlayedTimeForSerial(const std::string&, std::time_t, std::time_t = 0) {}
inline std::string GetCoverImagePathForEntry(const Entry*) { return {}; }
inline std::string GetGameIconPath(std::string_view, std::string_view, std::string_view, u32 = 0) { return {}; }
inline std::string GetAchievementGameBadgePath(u32) { return {}; }

} // namespace GameList

namespace Host {
inline void RefreshGameListAsync(bool invalidate_cache) {}
inline void CancelGameListRefresh() {}
inline void OnGameListEntriesChanged(std::span<const u32> changed_indices) {}
} // namespace Host
PATCHEND
# Modify: src/core/gdb_server.h
ed -s 'src/core/gdb_server.h' <<'PATCHEND'
25a

#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "gdb_server_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/gdb_server_libretro.h
cat > 'src/core/gdb_server_libretro.h' <<'PATCHEND'
#pragma once

#include "common/types.h"

namespace GDBServer {
inline bool Initialize(u16) { return false; }
inline bool HasAnyClients() { return false; }
inline void PollUntil(u64) {}
inline void Shutdown() {}
inline void OnSystemPaused() {}
inline void OnSystemResumed() {}
} // namespace GDBServer
PATCHEND
# Modify: src/core/gpu.cpp
ed -s 'src/core/gpu.cpp' <<'PATCHEND'
643,647s/^/  /
300s/16/32/
1249s/16/32/
1251s/16/32/
1253s/16/32/
1488s/ALWAYS_INLINE //
4061a

#endif
.
4009a
#ifdef __LIBRETRO__
  return;
#else

.
1799d
1798a
            static_cast<double>(s_locals.active_ticks_since_last_update) / frames_per_window);
.
1794,1795d
1793a
    (static_cast<double>(SystemTicksToGPUTicks(System::ScaleTicksToOverclock(System::MASTER_CLOCK))) *
     (frames_per_window / static_cast<double>(ComputeVerticalFrequency())));
.
1791a
  // The accumulation window spans frames_per_window frames, i.e. that many divided by the
  // vertical frequency seconds of console time - half a second in the x2 force-timing modes.
.
1789d
1788a
  if ((frame_number % static_cast<u32>(frames_per_window)) != 0) [[likely]]
.
1787a
  const double frames_per_window = s_locals.GPUSTAT.pal_mode ? 50.0 : 60.0;
.
1650,1651d
1649a
    const u32 hblank_timer_ticks =
      lines_to_draw - BoolToUInt32(prev_tick >= static_cast<TickCount>(cs.horizontal_active_end)) +
      BoolToUInt32(cs.current_tick_in_scanline >= static_cast<TickCount>(cs.horizontal_active_end));
.
1634,1635d
1633a
  u32 lines_to_draw = static_cast<u32>(cs.current_tick_in_scanline / static_cast<TickCount>(cs.horizontal_total));
  cs.current_tick_in_scanline %= static_cast<TickCount>(cs.horizontal_total);
.
1624,1625d
1623a
      const u32 hblank_timer_ticks =
        BoolToUInt32(cs.current_tick_in_scanline >= static_cast<TickCount>(cs.horizontal_active_end)) -
        BoolToUInt32(prev_tick >= static_cast<TickCount>(cs.horizontal_active_end));
.
1617d
1616a
  if (cs.current_tick_in_scanline < static_cast<TickCount>(cs.horizontal_total))
.
1590,1591d
1589a
  cs.in_hblank = (cs.current_tick_in_scanline < static_cast<TickCount>(cs.horizontal_active_start) ||
                  cs.current_tick_in_scanline >= static_cast<TickCount>(cs.horizontal_active_end));
.
1584d
1583a
  return (ticks >= static_cast<TickCount>(cs.horizontal_total));
.
1571d
1570a
    {
      ticks_until_hblank_start_or_end = static_cast<TickCount>(cs.horizontal_active_end) - cs.current_tick_in_scanline;
    }
.
1566,1569d
1565a
    if (cs.current_tick_in_scanline >= static_cast<TickCount>(cs.horizontal_active_end))
    {
      ticks_until_hblank_start_or_end = static_cast<TickCount>(cs.horizontal_total) - cs.current_tick_in_scanline +
                                        static_cast<TickCount>(cs.horizontal_active_start);
    }
    else if (cs.current_tick_in_scanline < static_cast<TickCount>(cs.horizontal_active_start))
    {
      ticks_until_hblank_start_or_end =
        static_cast<TickCount>(cs.horizontal_active_start) - cs.current_tick_in_scanline;
    }
.
1553d
1552a
  TickCount ticks_until_event =
    lines_until_event * static_cast<TickCount>(cs.horizontal_total) - cs.current_tick_in_scanline;
.
1512a

#ifdef __LIBRETRO__
bool GPU::IsDisplayAreaColorDepth24()
{
  return s_locals.GPUSTAT.display_area_color_depth_24;
}

u16 GPU::GetDisplayAddressStartX()
{
  return s_locals.crtc_state.regs.X;
}
#endif
.
1258d
1257a
  cs.current_tick_in_scanline %= static_cast<TickCount>(cs.horizontal_total);
.
1255,1256d
1254a
    static_cast<u32>(System::ScaleTicksToOverclock(static_cast<TickCount>(cs.horizontal_active_end)));
  cs.horizontal_total = static_cast<u32>(System::ScaleTicksToOverclock(static_cast<TickCount>(cs.horizontal_total)));
.
1229d
1228a
  else if (!s_locals.GPUSTAT.pal_mode && ForcesPALTiming(force_timing))
.
1211d
1210a
  if (s_locals.GPUSTAT.pal_mode && ForcesNTSCTiming(force_timing))
.
1207d
1206a
    (std::min<u32>(cs.regs.X2.GetValue(), cs.horizontal_total) / cs.dot_clock_divider) * cs.dot_clock_divider;
.
1205d
1204a
    (std::min<u32>(cs.regs.X1.GetValue(), cs.horizontal_total) / cs.dot_clock_divider) * cs.dot_clock_divider;
.
1195a
  // The video clock is the console's, regardless of which timing is being forced; only the x2
  // modes change it. 709379/715909 CRTC ticks per 451584 system ticks == 53203425/53693175Hz.
  const ForceVideoTimingMode force_timing = g_settings.gpu_force_video_timing;
  s_locals.crtc_ticks_numerator =
    (s_locals.console_is_pal ? 709379u : 715909u) * GetCRTCClockMultiplier(force_timing);

.
1043d
1042a
  const TickCount ticks_per_frame =
    static_cast<TickCount>(cs.horizontal_total) * static_cast<TickCount>(cs.vertical_total);
.
1011d
1010a
  mul *= u64(s_locals.crtc_ticks_numerator);
.
1002,1005d
1001a
  const u64 den = u64(s_locals.crtc_ticks_numerator);
  return static_cast<TickCount>((u64(gpu_ticks) * u64(451584) + u64(fractional_ticks) + (den - 1)) / den);
.
996d
995a
  // 451584 system ticks == MASTER_CLOCK / 75, so the video clock is the numerator times 75:
  // 53693175Hz for NTSC, 53203425Hz for PAL, doubled in the x2 force-timing modes.
  return static_cast<TickCount>(s_locals.crtc_ticks_numerator * 75u);
.
647a
  }
.
642a
  if (sw.GetVersion() < 93) [[unlikely]]
  {
    // Horizontal CRTC fields were u16, sized for the old 1000% overclock cap.
    u16 horizontal_total_16 = Truncate16(s_locals.crtc_state.horizontal_total);
    u16 horizontal_display_start_16 = Truncate16(s_locals.crtc_state.horizontal_display_start);
    u16 horizontal_display_end_16 = Truncate16(s_locals.crtc_state.horizontal_display_end);
    sw.Do(&horizontal_total_16);
    sw.Do(&s_locals.crtc_state.horizontal_visible_start);
    sw.Do(&s_locals.crtc_state.horizontal_visible_end);
    sw.Do(&horizontal_display_start_16);
    sw.Do(&horizontal_display_end_16);
    if (sw.IsReading())
    {
      s_locals.crtc_state.horizontal_total = horizontal_total_16;
      s_locals.crtc_state.horizontal_display_start = horizontal_display_start_16;
      s_locals.crtc_state.horizontal_display_end = horizontal_display_end_16;
    }
  }
  else
  {
.
445a
    // Retire the ticks accrued under the old video clock before changing it, otherwise the x2
    // modes would convert up to a frame's worth of pending system ticks at the wrong rate.
    if (s_locals.crtc_tick_event.IsActive())
      SynchronizeCRTC();

.
329a

  // CRTC ticks elapsed per 451584 system ticks, i.e. the video clock divided by 75. Derived in
  // UpdateCRTCConfig() from the console's region and the force-timing clock multiplier.
  u32 crtc_ticks_numerator = 715909;
.
297,298d
296a
  u32 horizontal_active_start;
  u32 horizontal_active_end;
.
292,293d
291a
  // Horizontal fields are in overclock-scaled dots: at the 2000% cap they reach 3413*20 = 68260,
  // so they must stay wider than u16. Vertical fields count lines and are never scaled.
  u32 horizontal_display_start;
  u32 horizontal_display_end;
.
142a
}

// Force-timing helpers. The "x2" modes double the video clock only: the line/tick counts, and
// therefore the active picture, are unchanged, but the CRTC scans them out twice as fast
// relative to the CPU. Since the SPU and CD-ROM stay on the (overclock-scaled) system clock,
// and the frame throttle follows the vertical frequency, audio keeps its native rate and pitch.
ALWAYS_INLINE constexpr u32 GetCRTCClockMultiplier(ForceVideoTimingMode mode)
{
  switch (mode)
  {
    case ForceVideoTimingMode::Autox2:
    case ForceVideoTimingMode::NTSCx2:
    case ForceVideoTimingMode::PALx2:
      return 2u;

    default:
      return 1u;
  }
}
ALWAYS_INLINE constexpr bool ForcesNTSCTiming(ForceVideoTimingMode mode)
{
  return (mode == ForceVideoTimingMode::NTSC || mode == ForceVideoTimingMode::NTSCx2);
}
ALWAYS_INLINE constexpr bool ForcesPALTiming(ForceVideoTimingMode mode)
{
  return (mode == ForceVideoTimingMode::PAL || mode == ForceVideoTimingMode::PALx2);
.
114d
113a
/// Exposed (non-static) so the libretro frontend can query display-off state.
bool IsDisplayDisabled();
.
49a
#endif
.
48a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/gpu.h
ed -s 'src/core/gpu.h' <<'PATCHEND'
100a
#ifdef __LIBRETRO__
bool IsDisplayAreaColorDepth24();

u16 GetDisplayAddressStartX();

bool IsDisplayDisabled();
#endif

.
wq
PATCHEND
# Modify: src/core/gpu_backend.cpp
ed -s 'src/core/gpu_backend.cpp' <<'PATCHEND'
372s/^/  /
375s/^/  /
382,384s/^/  /
393,394s/^  //
628a
#endif
.
612a
#ifdef __LIBRETRO__
    ReleaseQueuedFrame();
#else
.
400d
399a
    result = states.size();
.
395a
        return;
.
394a

        // Free anything that was allocated.
        for (size_t j = 0; j <= i; j++)
        {
          states[j].state_data.deallocate();
          states[j].vram_texture.reset();
.
392d
391a
          }
          backend->RestoreDeviceContext();
          result = i;
.
390d
389a
            states[j].gpu_state_data.deallocate();
            states[j].gpu_state_size = 0;
.
387,388d
386a
          for (size_t j = i; j < states.size(); j++)
.
385d
384a
          if (backend->AllocateMemorySaveState(states[i], error))
            continue;
        }

        if (allow_partial && i > 0)
.
381d
380a
        if (g_gpu_device)
        {
.
374a
    if (g_gpu_device)
.
372a
      else
        states[i].vram_texture.reset();
    }
.
371a
    {
      if (g_gpu_device)
.
364,365d
363a
  size_t result = 0;
  VideoThread::RunOnThreadAndSync([states, error, allow_partial, &result]() {
.
362d
361a
size_t GPUBackend::AllocateMemorySaveStates(std::span<System::MemorySaveState> states, Error* error,
                                            bool allow_partial)
.
150a
#endif
.
147a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/gpu_backend.h
ed -s 'src/core/gpu_backend.h' <<'PATCHEND'
197a
#endif
.
195a
#ifdef __LIBRETRO__
inline void FrameDoneOnVideoThread(GPUBackend*, u32) {}
#else
.
101a

  static u32 GetDrawnPrimitiveCount() { return s_counters.num_primitives; }
.
81a
#endif
.
80a
#ifdef __LIBRETRO__
  virtual void UpdatePostProcessingSettings(bool force_reload) {}
#else
.
72d
71a
  static size_t AllocateMemorySaveStates(std::span<System::MemorySaveState> states, Error* error,
                                         bool allow_partial = false);
.
wq
PATCHEND
# Modify: src/core/gpu_hw.cpp
ed -s 'src/core/gpu_hw.cpp' <<'PATCHEND'
4954a
#endif
.
4931a
#ifndef __LIBRETRO__
.
4928a
#endif
.
4915a
#ifndef __LIBRETRO__
.
4750a
#endif
.
4743a
#ifndef __LIBRETRO__
.
4711a
  }
.
4710a
  {
.
4700a
      }
.
4699a
      {
.
4694a
        }
.
4693a
        {
.
4687a
#endif
.
4673a
#ifndef __LIBRETRO__
.
4664d
4647a
#endif
.
4645a
#ifdef __LIBRETRO__
      const ExtractUniforms uniforms = {reinterpret_start_x, scaled_vram_offset_y, skip_x,
                                        static_cast<u32>(line_skip ? 2 : 1)};
#else
.
4644a
#endif
.
4642a
#ifdef __LIBRETRO__
        u32 skip_x;
        u32 line_skip;
#else
.
4596a
#endif
.
4586a
#ifndef __LIBRETRO__
.
4551a
#if defined(__LIBRETRO__) && !defined(__APPLE__)
    if (!m_vram_dirty_draw_rect.eq(INVALID_RECT) || !m_vram_dirty_write_rect.eq(INVALID_RECT))
      UpdateVRAMReadTexture(!m_vram_dirty_draw_rect.eq(INVALID_RECT), !m_vram_dirty_write_rect.eq(INVALID_RECT));
#endif

.
4550a
#endif
.
4549a
#ifdef __LIBRETRO__
           true)
#else
.
4544d
4538d
4537a
    VideoPresenter::SetDisplayDisabled();
.
4425a
#ifdef __LIBRETRO__
  BindVRAMRenderTarget();
  g_gpu_device->SetViewport(m_vram_texture->GetRect());
#endif

.
4117a

#ifdef __LIBRETRO__
    BindVRAMRenderTarget();
    g_gpu_device->SetViewport(m_vram_texture->GetRect());
#endif
.
3971a
#ifdef __LIBRETRO__
  BindVRAMRenderTarget();
  g_gpu_device->SetViewport(m_vram_texture->GetRect());
#endif

.
3804a
#ifdef __LIBRETRO__
  BindVRAMRenderTarget();
  g_gpu_device->SetViewport(m_vram_texture->GetRect());
#endif

.
2576a
#endif
.
2570a
#ifdef __LIBRETRO__
  if (texture_mode != static_cast<u8>(BatchTextureMode::Disabled))
  {
    g_gpu_device->SetTextureSampler(0, (m_use_texture_cache && texture) ? texture->texture : m_vram_read_texture.get(),
                                    g_gpu_device->GetNearestSampler());
  }
#else
.
2469a
#endif
.
2463a
#ifndef __LIBRETRO__
.
1175,1182d
1174a
    VERBOSE_LOG("Compiling shaders: {} of {} pipelines", m_progress, m_total);
.
1160d
1159a
  Error::SetStringView(error, "Startup was cancelled.");
.
342a
#endif
.
341a
#ifndef __LIBRETRO__
.
39a
#endif
.
38a
#ifndef __LIBRETRO__
.
15d
8d
4a
#ifdef __SWITCH__
#include <cstdio>
#endif
.
wq
PATCHEND
# Modify: src/core/gpu_hw.h
ed -s 'src/core/gpu_hw.h' <<'PATCHEND'
378a
#endif
.
377a
#ifndef __LIBRETRO__
.
275a
#endif
.
274a
#ifndef __LIBRETRO__
.
20a
#endif
.
17a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/gpu_hw_shadergen.cpp
ed -s 'src/core/gpu_hw_shadergen.cpp' <<'PATCHEND'
3919d
3918a
  #if API_OPENGL || API_OPENGL_ES || API_VULKAN || API_DEKO3D
.
3335,3337d
3334a
)";
#ifdef __LIBRETRO__
  ss << "  uint2 icoords = uint2(uint(v_pos.x) + u_skip_x, uint(v_pos.y) * u_line_skip);\n";
#else
  ss << "  float2 v_pos_floored = floor(v_pos.xy);\n";
  ss << "  uint2 icoords = uint2(v_pos_floored.x + u_skip_x, v_pos_floored.y * u_line_skip);\n";
#endif
  ss << R"(  int2 wrapped_coords = int2((icoords + u_vram_offset) % VRAM_SIZE);
.
3277a
#endif
.
3276a
#ifdef __LIBRETRO__
  DeclareUniformBuffer(ss, {"uint2 u_vram_offset", "uint u_skip_x", "uint u_line_skip"}, true);
#else
.
205d
204a
#if API_OPENGL || API_OPENGL_ES || API_VULKAN || API_DEKO3D
.
115d
114a
  #if API_OPENGL || API_OPENGL_ES || API_VULKAN || API_DEKO3D
.
wq
PATCHEND
# Modify: src/core/gpu_hw_texture_cache.cpp
ed -s 'src/core/gpu_hw_texture_cache.cpp' <<'PATCHEND'
3538s/fals/tru/
3490,3493d
3489a
    VERBOSE_LOG("Preloading replacement textures: {} of {}", num_textures_loaded, total_textures);                     \
.
12d
5d
wq
PATCHEND
# Modify: src/core/gpu_sw.cpp
ed -s 'src/core/gpu_sw.cpp' <<'PATCHEND'
418d
417a
      VideoPresenter::SetDisplayDisabled();
.
411a
#ifdef __LIBRETRO__
  return;
#endif
.
357d
356a
        const u8 shift = static_cast<u8>((skip_x + col) & 1u) * 8;
.
52a
#endif
.
51d
38a
#ifdef __LIBRETRO__
  m_16bit_display_format = GPUTextureFormat::RGBA8;
#else
.
wq
PATCHEND
# Modify: src/core/gte.cpp
ed -s 'src/core/gte.cpp' <<'PATCHEND'
1901a
#endif
.
1768a
#ifdef __LIBRETRO__
  return;
#else
.
889,900d
781,792d
344a
  s_config.aspect_ratio = GTEAspectRatio::Custom;

  DEV_COLOR_LOG(StrongOrange, "GTE aspect ratio correction set to {}:{}", aspect.numerator, aspect.denominator);
.
342d
339d
331,335d
330a
  // (4/3) / (num/denom) = (4*denom) / (3*num), reduced by gcd
.
318,326d
317a
    s_config.aspect_ratio = GTEAspectRatio::None;
.
308,316d
307a
  if (aspect == DisplayAspectRatio::Auto() || aspect == DisplayAspectRatio{4, 3})
.
53,55d
19a
#endif
.
18a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/guncon.cpp
ed -s 'src/core/guncon.cpp' <<'PATCHEND'
186a
void GunCon::SetNormalizedPosition(float norm_x, float norm_y, bool offscreen)
{
  m_shoot_offscreen = offscreen;
  InjectNormalizedPosition(norm_x, norm_y, offscreen);
}

.
wq
PATCHEND
# Modify: src/core/guncon.h
ed -s 'src/core/guncon.h' <<'PATCHEND'
41a
  void SetNormalizedPosition(float norm_x, float norm_y, bool offscreen);

.
wq
PATCHEND
# Modify: src/core/host.h
ed -s 'src/core/host.h' <<'PATCHEND'
55a
#endif
.
38a
#ifdef __LIBRETRO__
inline void OpenURL(std::string_view) {}
inline std::string GetClipboardText() { return {}; }
inline bool CopyTextToClipboard(std::string_view) { return false; }
inline std::span<const std::pair<const char*, const char*>> GetAvailableLanguageList() { return {}; }
inline const char* GetLanguageName(std::string_view) { return ""; }
inline bool ChangeLanguage(const char*) { return false; }
#else
.
20a

inline void AddOSDMessage(OSDMessageType, std::string) {}
inline void AddKeyedOSDMessage(OSDMessageType, std::string, std::string) {}
inline void AddIconOSDMessage(OSDMessageType, std::string, const char*, std::string) {}
inline void AddIconOSDMessage(OSDMessageType, std::string, const char*, std::string, std::string) {}
inline void AddIconOSDMessage(OSDMessageType, std::string, std::string, std::string, std::string) {}
inline void RemoveKeyedOSDMessage(std::string) {}
inline void ClearOSDMessages() {}

#ifdef __LIBRETRO__
std::optional<DynamicHeapArray<u8>> ReadResourceFile(std::string_view filename, Error* error);

std::optional<std::time_t> GetResourceFileTimestamp(std::string_view filename);
#endif
.
19a
enum class OSDMessageType : u8
{
  Error,
  Warning,
  Info,
  Quick,
  Persistent,

  MaxCount
};

.
9a
#include <string>
.
7a
#ifdef __LIBRETRO__
#include "common/heap_array.h"

#include <ctime>
#include <optional>
#endif

.
wq
PATCHEND
# Modify: src/core/imgui_overlays.h
ed -s 'src/core/imgui_overlays.h' <<'PATCHEND'
51a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "imgui_overlays_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/imgui_overlays_libretro.h
cat > 'src/core/imgui_overlays_libretro.h' <<'PATCHEND'
#pragma once

#include "util/imgui_manager.h"

class SettingsInterface;
class GPUBackend;

namespace ImGuiManager {
inline void RenderTextOverlays(const GPUBackend*) {}
inline u8 LoadDebugWindowVisibility(const SettingsInterface&) { return 0; }
inline void SaveDebugWindowVisibility(SettingsInterface&, u8) {}
inline bool IsSPUDebugWindowVisible(u8) { return false; }
inline void RenderDebugWindows() {}
inline void DestroyAllDebugWindows() {}
inline void RenderOverlayWindows() {}
inline void DestroyOverlayTextures() {}
} // namespace ImGuiManager

namespace SaveStateSelectorUI {
inline constexpr float DEFAULT_OPEN_TIME = 7.5f;
inline bool IsOpen() { return false; }
inline void Open(float = DEFAULT_OPEN_TIME) {}
inline void RefreshList() {}
inline void Clear() {}
inline void ClearList() {}
inline void Close() {}
inline void SelectNextSlot(bool) {}
inline void SelectPreviousSlot(bool) {}
inline s32 GetCurrentSlot() { return 0; }
inline bool IsCurrentSlotGlobal() { return false; }
inline void LoadCurrentSlot() {}
inline void SaveCurrentSlot() {}
} // namespace SaveStateSelectorUI
PATCHEND
# Modify: src/core/jogcon.cpp
ed -s 'src/core/jogcon.cpp' <<'PATCHEND'
294a
    if (s_vibration_callback)
      s_vibration_callback(m_index, 0, f_strength);
.
274a
      if (s_vibration_callback)
        s_vibration_callback(m_index, 0, 0.0f);
.
wq
PATCHEND
# Modify: src/core/justifier.cpp
ed -s 'src/core/justifier.cpp' <<'PATCHEND'
66s/^/  /
60s/16/32/
188s/16/32/
246a
}

void Justifier::SetNormalizedPosition(float norm_x, float norm_y, bool offscreen)
{
  // Host drives off-screen via the injected position; keep the native shoot-off-screen reload counter dormant.
  m_shoot_offscreen = 0;
  InjectNormalizedPosition(norm_x, norm_y, offscreen);
.
66a
  }
.
65a
  if (sw.GetVersion() < 93) [[unlikely]]
  {
    // m_irq_tick was u16, sized for the old 1000% overclock cap.
    u16 irq_tick_16 = Truncate16(irq_tick);
    sw.Do(&irq_tick_16);
    irq_tick = irq_tick_16;
  }
  else
  {
.
12a
#include "common/bitutils.h"
.
wq
PATCHEND
# Modify: src/core/justifier.h
ed -s 'src/core/justifier.h' <<'PATCHEND'
83s/16/32/
44a
  void SetNormalizedPosition(float norm_x, float norm_y, bool offscreen);

.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/libretro_stubs.cpp
cat > 'src/core/libretro_stubs.cpp' <<'PATCHEND'

#include "discord_presence.h"
#include "settings.h"
#include "util/input_manager.h"

#include <array>

void Settings::SetDefaultHotkeyConfig(SettingsInterface& si)
{
  si.ClearSection("Hotkeys");
}

namespace Core {

std::span<const HotkeyInfo> GetHotkeyList()
{
  static constexpr std::array<HotkeyInfo, 0> s_hotkeys = {};
  return s_hotkeys;
}

} // namespace Core

namespace DiscordPresence {

bool Initialize()
{
  return false;
}

void Shutdown()
{
}

void Poll()
{
}

void Update(bool is_new_session)
{
}

void UpdateDetails(std::string_view badge_url, std::string_view state)
{
}

} // namespace DiscordPresence
PATCHEND
# Modify: src/core/lightgun_controller.cpp
ed -s 'src/core/lightgun_controller.cpp' <<'PATCHEND'
95a
}

void LightgunController::InjectNormalizedPosition(float norm_x, float norm_y, bool offscreen)
{
  if (offscreen)
  {
    m_injected_display_pos = GSVector2(-1.0f, -1.0f);
    return;
  }

  const GSVector4i active_rect = GPU::GetCRTCVideoActiveRect();
  m_injected_display_pos = GSVector2(std::clamp(norm_x, 0.0f, 1.0f) * static_cast<float>(active_rect.width()),
                                     std::clamp(norm_y, 0.0f, 1.0f) * static_cast<float>(active_rect.height()));
.
90d
89a
  GSVector2 display_pos = GPU::ConvertScreenCoordinatesToDisplayCoordinates(GSVector2(window_x, window_y));
  if (m_injected_display_pos.has_value()) // [goose] host-provided normalized aim overrides the emulated pointer
    display_pos = m_injected_display_pos.value();
.
wq
PATCHEND
# Modify: src/core/lightgun_controller.h
ed -s 'src/core/lightgun_controller.h' <<'PATCHEND'
76a

  std::optional<GSVector2> m_injected_display_pos;
.
57a
  void InjectNormalizedPosition(float norm_x, float norm_y, bool offscreen);

.
8a
#include <optional>
.
7a
#include "common/gsvector.h"

.
wq
PATCHEND
# Modify: src/core/mdec.cpp
ed -s 'src/core/mdec.cpp' <<'PATCHEND'
1291a

#endif
.
1258a
#ifdef __LIBRETRO__
  return;
#else

.
19a
#endif
.
18a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/negcon_rumble.cpp
ed -s 'src/core/negcon_rumble.cpp' <<'PATCHEND'
202a
    if (s_vibration_callback)
      s_vibration_callback(m_index, motor, hvalue);
.
wq
PATCHEND
# Modify: src/core/pcdrv.h
ed -s 'src/core/pcdrv.h' <<'PATCHEND'
18a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "pcdrv_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/pcdrv_libretro.h
cat > 'src/core/pcdrv_libretro.h' <<'PATCHEND'
#pragma once

namespace PCDrv {
inline void Initialize() {}
inline void Shutdown() {}
inline void Reset() {}
} // namespace PCDrv
PATCHEND
# Modify: src/core/pch.h
ed -s 'src/core/pch.h' <<'PATCHEND'
6a
#include "host.h"
#include "util/translation.h"
.
wq
PATCHEND
# Modify: src/core/performance_counters.cpp
ed -s 'src/core/performance_counters.cpp' <<'PATCHEND'
261s/^/  /
260a
  if (g_gpu_device)
.
240d
239a
  if (g_gpu_device && g_gpu_device->IsGPUTimingEnabled())
.
wq
PATCHEND
# Modify: src/core/psf_loader.h
ed -s 'src/core/psf_loader.h' <<'PATCHEND'
61a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "psf_loader_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/psf_loader_libretro.h
cat > 'src/core/psf_loader_libretro.h' <<'PATCHEND'
#pragma once

#include "types.h"

#include <string>

class Error;

namespace PSFLoader {

class File
{
public:
  bool Load(const char*, Error*) { return false; }
  DiscRegion GetRegion() const { return DiscRegion::Other; }
};

inline bool Load(const std::string&, Error*) { return false; }

} // namespace PSFLoader
PATCHEND
# Modify: src/core/save_state_version.h
ed -s 'src/core/save_state_version.h' <<'PATCHEND'
9s/2/3/2
wq
PATCHEND
# Modify: src/core/settings.cpp
ed -s 'src/core/settings.cpp' <<'PATCHEND'
3113a
#endif
.
3092a
#ifdef __LIBRETRO__
  EnsureFolderExists(DataRoot); // system_dir/goosestation/ — parent for Cache
  EnsureFolderExists(Cache);    // compiled shader/texture cache
#else
.
2300a
  TRANSLATE_DISAMBIG_NOOP("Settings", "Auto-Detect x2 (100/120 Hz)", "ForceVideoTiming"),
  TRANSLATE_DISAMBIG_NOOP("Settings", "NTSC x2 (120 Hz)", "ForceVideoTiming"),
  TRANSLATE_DISAMBIG_NOOP("Settings", "PAL x2 (100 Hz)", "ForceVideoTiming"),
.
2292,2294d
2291a
  "Disabled", "NTSC", "PAL", "Autox2", "NTSCx2", "PALx2",
.
1774a
#endif

#ifdef __SWITCH__
    case RenderAPI::Deko3D:
      return GPURenderer::HardwareDeko3D;
.
1741a
#ifdef __SWITCH__
    case GPURenderer::HardwareDeko3D:
      return RenderAPI::Deko3D;
#endif
.
1690a
#endif
#ifdef __SWITCH__
  TRANSLATE_DISAMBIG_NOOP("Settings", "Deko3D", "GPURenderer"),
.
1674a
#ifdef __SWITCH__
  "Deko3D",
#endif
.
154,158d
153a
const MediaCaptureBackend Settings::DEFAULT_MEDIA_CAPTURE_BACKEND = MediaCaptureBackend::MaxCount;
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/skip_engine.cpp
cat > 'src/core/skip_engine.cpp' <<'PATCHEND'
#include "skip_engine.h"

#include "bus.h"
#include "cdrom.h"
#include "controller.h"
#include "gpu_backend.h"
#include "mdec.h"
#include "pad.h"

#include <ctime>
#include <functional>
#include "system.h"

#include "common/log.h"

#include <rc_runtime_types.h>

#include "ryml.hpp"
#include "common/ryml_helpers.h"

#include <cstdio>
#include <cstring>
#include <iterator>
#include <map>
#include <string>
#include <vector>

LOG_CHANNEL(SkipEngine);

namespace SkipEngine {

extern const char g_default_skip_yaml[];

namespace {

struct ActiveRule
{
  std::vector<u8> start_buf;
  std::vector<u8> stop_buf;
  rc_trigger_t* start = nullptr;
  rc_trigger_t* stop = nullptr;
  u32 max_frames = 0;
  bool prev_start = false; // previous frame's start-condition state (own edge detection)
  bool ui_enabled = true;  // live per-rule gate (per-rule core option); not the YAML tombstone
  std::string name;
};
std::vector<ActiveRule> s_active; // rules loaded for the current game

enum class SkipSource : u8
{
  None,
  Rule,    // a per-game rcheevos rule (index into s_active)
  Generic, // a built-in game-agnostic detector (index into s_generic)
};
SkipSource s_skip_source = SkipSource::None;
int s_skip_index = -1; // index into s_active OR s_generic per s_skip_source (-1 = idle)

bool s_enabled = false; // per-game rule gate; off until the core option turns it on

bool s_skip_cd_loads = false;
bool s_skip_memcard = false;
u32 s_cd_load_niceness = 1; // 0 = skip everything; N = engage ≤N, disengage >N

u32 s_frame = 0;
u32 s_skip_start_frame = 0;
u32 s_last_skip_frames = 0;
bool s_show_notifications = true; // single gate for all skip OSD popups (rules + generic)

struct Rule
{
  std::string name;
  std::string start;
  std::string stop;
  u32 cap = 1200;
  bool disabled = false; // kept in the set (for persistence) but not loaded as a live trigger
};
struct Game
{
  std::string game_name; // human-readable; for YAML readability and overlay labels only
  std::vector<Rule> rules;
};
std::map<std::string, Game> s_games; // ordered for stable on-disk output
bool s_rules_loaded = false;
std::string s_rules_path;         // user-editable disk YAML
std::string s_active_name;        // label of the last-fired rule (or current game title)
std::string s_pending_game_name;  // title of the current game, for trainer-created entries
std::string s_current_serial;     // serial of the running game (for live rule refresh)

uint32_t Peek(uint32_t address, uint32_t num_bytes, void*)
{
  if (!g_bus.ram || (address + num_bytes) > g_bus.ram_size)
    return 0;
  uint32_t value = 0;
  std::memcpy(&value, g_bus.ram + address, num_bytes);
  return value;
}

u32 s_prev_primitives = 0;
u32 s_primitives_this_frame = 0;

bool AnyControllerInput()
{
  for (u32 slot = 0; slot < 2; slot++)
  {
    const Controller* c = Pad::GetController(slot);
    if (c && c->GetButtonStateBits() != 0)
      return true;
  }
  return false;
}

bool CdLoadActive()
{
  if (!CDROM::IsPureDataLoadActive() || MDEC::IsActive() || AnyControllerInput())
    return false;
  if (s_cd_load_niceness > 0 && s_primitives_this_frame > s_cd_load_niceness)
    return false;
  return true;
}
bool MemcardActive()
{
  return System::IsMemoryCardFastForwarding() && !AnyControllerInput();
}

constexpr u32 BACKOFF_CLEAR_FRAMES = 30;

struct GenericDetector
{
  const char* name;
  bool (*active)();
  const bool* enabled; // points to the module-level toggle
  u32 min_sustain;     // active frames required before engaging (debounce)
  u32 grace;           // inactive frames tolerated mid-skip before ending
  u32 cap;             // hard safety cap on a single skip region
  bool backoff_on_cap; // if a region ends by hitting the cap, stop firing until the signal goes
  u32 run = 0;         // consecutive active frames while idle (toward min_sustain)
  u32 idle = 0;        // consecutive inactive frames (toward grace while skipping, or toward
  bool backed_off = false; // currently suppressed after a capped region
};

GenericDetector s_generic[] = {
  {"CD load", &CdLoadActive, &s_skip_cd_loads, 10, 6, 3600, false},
  {"Memory card", &MemcardActive, &s_skip_memcard, 2, 6, 240, true},
};

bool AnyGenericEnabled()
{
  for (const GenericDetector& d : s_generic)
  {
    if (*d.enabled)
      return true;
  }
  return false;
}

rc_trigger_t* ParseTrigger(std::vector<u8>& buffer, const char* memaddr)
{
  const int size = rc_trigger_size(memaddr);
  if (size < 0)
  {
    ERROR_LOG("rc_trigger_size failed ({}) for '{}'", size, memaddr);
    return nullptr;
  }
  buffer.resize(static_cast<size_t>(size));
  return rc_parse_trigger(buffer.data(), memaddr, nullptr, 0);
}

void LoadGame(const std::string& serial, const Game& g)
{
  s_active.clear();
  for (const Rule& r : g.rules)
  {
    if (r.disabled)
      continue;
    ActiveRule ar;
    ar.start = ParseTrigger(ar.start_buf, r.start.c_str());
    ar.stop = ParseTrigger(ar.stop_buf, r.stop.c_str());
    ar.max_frames = r.cap;
    ar.name = r.name;
    if (ar.start && ar.stop)
      s_active.push_back(std::move(ar));
    else
      ERROR_LOG("Skip rule '{}' for {} failed to parse", r.name, serial);
  }
  INFO_LOG("Skip rules for {}: {} loaded", serial, s_active.size());
}

void RefreshActiveRules()
{
  const auto it = s_games.find(s_current_serial);
  if (it == s_games.end())
    return;

  std::map<std::string, bool> enabled_by_name;
  for (const ActiveRule& ar : s_active)
    enabled_by_name[ar.name] = ar.ui_enabled;

  if (s_skip_source == SkipSource::Rule) // drop an in-progress rule skip; leave generic alone
  {
    s_skip_source = SkipSource::None;
    s_skip_index = -1;
  }
  LoadGame(s_current_serial, it->second);

  for (ActiveRule& ar : s_active)
  {
    const auto e = enabled_by_name.find(ar.name);
    if (e != enabled_by_name.end())
      ar.ui_enabled = e->second;
  }
  if (!s_active.empty())
    s_active_name = it->second.game_name.empty() ? s_current_serial : it->second.game_name;
}

int NextSkipIndex(const Game& g)
{
  int max_n = 0;
  for (const Rule& r : g.rules)
  {
    int n = 0;
    if (std::sscanf(r.name.c_str(), "skip%d", &n) == 1 && n > max_n)
      max_n = n;
  }
  return max_n + 1;
}

void MergeRule(Game& dst, Rule r)
{
  const bool directive = r.start.empty() || r.stop.empty();
  for (Rule& e : dst.rules)
  {
    const bool same = (!r.name.empty() && e.name == r.name) ||
                      (r.name.empty() && e.start == r.start && e.stop == r.stop);
    if (same)
    {
      if (directive)
        e.disabled = r.disabled;
      else
        e = std::move(r);
      return;
    }
  }
  if (!directive)
    dst.rules.push_back(std::move(r));
}

void MergeInto(const std::string& serial, const Game& g)
{
  Game& dst = s_games[serial];
  if (!g.game_name.empty())
    dst.game_name = g.game_name;
  for (const Rule& r : g.rules)
    MergeRule(dst, r);
}

bool ParseRuleNode(const ryml::ConstNodeRef& node, Rule& r)
{
  GetStringFromObject(node, "name", &r.name);
  GetStringFromObject(node, "start", &r.start);
  GetStringFromObject(node, "stop", &r.stop);
  GetIntFromObject(node, "max_frames", &r.cap);
  GetBoolFromObject(node, "disabled", &r.disabled);
  const bool has_cond = !r.start.empty() && !r.stop.empty();
  return has_cond || (!r.name.empty() && r.disabled);
}

void ParseGameNode(const std::string& serial, const ryml::ConstNodeRef& node)
{
  Game g;
  GetStringFromObject(node, "game_name", &g.game_name);

  const ryml::ConstNodeRef rules = node.find_child(to_csubstr("rules"));
  if (rules.valid() && rules.has_children())
  {
    for (const ryml::ConstNodeRef& rn : rules.cchildren())
    {
      Rule r;
      if (ParseRuleNode(rn, r))
        g.rules.push_back(std::move(r));
    }
  }
  else
  {
    Rule r;
    if (ParseRuleNode(node, r))
      g.rules.push_back(std::move(r));
  }

  if (g.rules.empty())
    return;

  MergeInto(serial, g);

  const ryml::ConstNodeRef serials = node.find_child(to_csubstr("serials"));
  if (serials.valid() && serials.has_children())
  {
    for (const ryml::ConstNodeRef& s : serials.cchildren())
      MergeInto(std::string(to_stringview(s.val())), g);
  }
}

void ParseRulesYaml(const char* text)
{
  std::vector<char> buf(text, text + std::strlen(text));
  if (buf.empty())
    return;
  const ryml::Tree tree = ryml::parse_in_place(to_csubstr("skip_rules"), c4::substr(buf.data(), buf.size()));
  const ryml::ConstNodeRef root = tree.rootref();
  if (!root.valid() || !root.has_children())
    return;

  for (const ryml::ConstNodeRef& node : root.cchildren())
  {
    if (!node.has_key())
      continue;
    ParseGameNode(std::string(to_stringview(node.key())), node);
  }
}

void EnsureRulesLoaded()
{
  if (s_rules_loaded)
    return;
  s_rules_loaded = true;
  SetRymlCallbacks(); // so a malformed disk file logs instead of aborting

  ParseRulesYaml(g_default_skip_yaml); // embedded defaults (base layer)
  if (s_rules_path.empty())
    return;

  std::FILE* fp = std::fopen(s_rules_path.c_str(), "rb");
  if (fp)
  {
    std::fseek(fp, 0, SEEK_END);
    const long size = std::ftell(fp);
    std::fseek(fp, 0, SEEK_SET);
    if (size > 0)
    {
      std::string content(static_cast<size_t>(size), '\0');
      if (std::fread(content.data(), 1, content.size(), fp) == content.size())
        ParseRulesYaml(content.c_str()); // disk overrides/extends the embedded set
    }
    std::fclose(fp);
    INFO_LOG("Loaded skip rules for {} game(s) (embedded + {})", s_games.size(), s_rules_path);
  }
  else
  {
    std::FILE* out = std::fopen(s_rules_path.c_str(), "wb");
    if (out)
    {
      std::fwrite(g_default_skip_yaml, 1, std::strlen(g_default_skip_yaml), out);
      std::fclose(out);
      INFO_LOG("Wrote default skip rules to {}", s_rules_path);
    }
  }
}

void SaveRulesToDisk()
{
  if (s_rules_path.empty())
    return;
  std::FILE* fp = std::fopen(s_rules_path.c_str(), "wb");
  if (!fp)
  {
    ERROR_LOG("Failed to write skip rules to {}", s_rules_path);
    return;
  }
  std::fputs("# GooseStation skip rules (auto-managed; the trainer appends here).\n", fp);
  std::fputs("# Per serial: optional game_name + a 'rules' list (each rcheevos start/stop + frame cap).\n", fp);
  for (const auto& [serial, g] : s_games)
  {
    std::fprintf(fp, "%s:\n", serial.c_str());
    if (!g.game_name.empty())
      std::fprintf(fp, "  game_name: \"%s\"\n", g.game_name.c_str());
    std::fputs("  rules:\n", fp);
    for (const Rule& r : g.rules)
    {
      std::fprintf(fp, "    - name: \"%s\"\n      start: \"%s\"\n      stop: \"%s\"\n      max_frames: %u\n",
                   r.name.c_str(), r.start.c_str(), r.stop.c_str(), r.cap);
      if (r.disabled)
        std::fputs("      disabled: true\n", fp);
    }
  }
  std::fclose(fp);
}

} // namespace

void SetEnabled(bool enabled)
{
  s_enabled = enabled;
}

bool IsEnabled()
{
  return s_enabled;
}

void SetSkipCdLoads(bool enabled)
{
  s_skip_cd_loads = enabled;
}

void SetSkipMemoryCard(bool enabled)
{
  s_skip_memcard = enabled;
}


void SetCdLoadNiceness(u32 niceness)
{
  s_cd_load_niceness = niceness;
}

void SetRulesPath(const std::string& path)
{
  s_rules_path = path;
}

void OnGameChanged(const std::string& serial, const std::string& game_name)
{
  Reset();
  s_active.clear();
  s_active_name.clear();
  s_pending_game_name = game_name;
  s_current_serial = serial;

  EnsureRulesLoaded();
  const auto it = s_games.find(serial);
  if (it != s_games.end())
  {
    LoadGame(serial, it->second);
    if (!s_active.empty())
      s_active_name = it->second.game_name.empty() ? serial : it->second.game_name;
  }
}

const std::string& ActiveRuleName()
{
  return s_active_name;
}

u32 ActiveRuleCount()
{
  return static_cast<u32>(s_active.size());
}

std::string ActiveRuleNameAt(u32 index)
{
  if (index >= s_active.size())
    return {};
  return s_active[index].name;
}

void SetRuleEnabledAt(u32 index, bool enabled)
{
  if (index >= s_active.size())
    return;
  s_active[index].ui_enabled = enabled;
}

void AddOrUpdateRule(const std::string& serial, const std::string& name, const std::string& start,
                     const std::string& stop, u32 cap)
{
  EnsureRulesLoaded();
  if (serial.empty() || start.empty() || stop.empty())
    return;

  Game& g = s_games[serial];
  if (g.game_name.empty() && !s_pending_game_name.empty())
    g.game_name = s_pending_game_name;

  for (Rule& r : g.rules)
  {
    if (r.start == start && r.stop == stop)
    {
      if (!name.empty())
        r.name = name;
      r.cap = cap;
      SaveRulesToDisk();
      if (serial == s_current_serial)
        RefreshActiveRules();
      INFO_LOG("Updated skip rule for {} (\"{}\")", serial, r.name);
      return;
    }
  }

  std::string final_name = name;
  if (final_name.empty())
    final_name = "skip" + std::to_string(NextSkipIndex(g));
  g.rules.push_back(Rule{final_name, start, stop, cap});
  SaveRulesToDisk();
  if (serial == s_current_serial)
    RefreshActiveRules();
  INFO_LOG("Added skip rule for {} (\"{}\"), {} total", serial, final_name, g.rules.size());
}

void Reset()
{
  s_skip_source = SkipSource::None;
  s_skip_index = -1;
  s_frame = 0;
  s_skip_start_frame = 0;
  for (ActiveRule& ar : s_active)
  {
    ar.prev_start = false;
    if (ar.start)
      rc_reset_trigger(ar.start);
    if (ar.stop)
      rc_reset_trigger(ar.stop);
  }
  for (GenericDetector& d : s_generic)
  {
    d.run = 0;
    d.idle = 0;
    d.backed_off = false;
  }
  s_prev_primitives = 0;
  s_primitives_this_frame = 0;
}

Event EndSkip(bool capped)
{
  s_last_skip_frames = s_frame - s_skip_start_frame;
  s_skip_source = SkipSource::None;
  s_skip_index = -1;
  for (ActiveRule& a : s_active)
    a.prev_start = (rc_test_trigger(a.start, Peek, nullptr, nullptr) != 0);
  return capped ? Event::StoppedCap : Event::Stopped;
}

Event Update()
{
  if (!System::IsValid())
    return Event::None;

  const bool rules_live = s_enabled && !s_active.empty();
  const bool generic_live = s_enabled && AnyGenericEnabled();
  if (!rules_live && !generic_live)
    return Event::None;

  s_frame++;

  const u32 prims = GPUBackend::GetDrawnPrimitiveCount();
  s_primitives_this_frame = (prims >= s_prev_primitives) ? (prims - s_prev_primitives) : 0;
  s_prev_primitives = prims;

  if (s_skip_source == SkipSource::None)
  {
    if (rules_live)
    {
      for (size_t i = 0; i < s_active.size(); i++)
      {
        ActiveRule& ar = s_active[i];
        if (!ar.ui_enabled) // turned off via its per-rule core option
          continue;
        const bool start_now = (rc_test_trigger(ar.start, Peek, nullptr, nullptr) != 0);
        const bool rose = start_now && !ar.prev_start;
        ar.prev_start = start_now;
        if (rose)
        {
          s_skip_source = SkipSource::Rule;
          s_skip_index = static_cast<int>(i);
          s_skip_start_frame = s_frame;
          s_active_name = ar.name;
          return Event::Started;
        }
      }
    }

    for (size_t i = 0; i < std::size(s_generic); i++)
    {
      GenericDetector& d = s_generic[i];
      if (!*d.enabled)
      {
        d.run = 0;
        d.backed_off = false;
        continue;
      }
      const bool act = d.active();
      if (d.backed_off)
      {
        if (act)
          d.idle = 0;
        else if (++d.idle >= BACKOFF_CLEAR_FRAMES)
          d.backed_off = false;
        d.run = 0;
        continue;
      }
      if (act)
      {
        if (++d.run >= d.min_sustain)
        {
          s_skip_source = SkipSource::Generic;
          s_skip_index = static_cast<int>(i);
          s_skip_start_frame = s_frame;
          s_active_name = d.name;
          d.run = 0;
          d.idle = 0;
          DEV_LOG("{} skip engaged @frame {} | prims={} drive={} mdec={} input={}",
                   d.name, s_frame, s_primitives_this_frame,
                   CDROM::GetDriveStateName(), MDEC::IsActive(), AnyControllerInput());
          return Event::Started;
        }
      }
      else
      {
        d.run = 0;
      }
    }
    return Event::None;
  }

  if (s_skip_source == SkipSource::Rule)
  {
    ActiveRule& ar = s_active[static_cast<size_t>(s_skip_index)];
    const bool stop_now = (rc_test_trigger(ar.stop, Peek, nullptr, nullptr) != 0);
    const bool cap = ((s_frame - s_skip_start_frame) >= ar.max_frames);
    if (stop_now || cap)
      return EndSkip(cap);
    return Event::None;
  }

  GenericDetector& d = s_generic[static_cast<size_t>(s_skip_index)];
  if (d.active())
    d.idle = 0;
  else
    d.idle++;
  const u32 skipped = s_frame - s_skip_start_frame;
  const bool cap = (skipped >= d.cap);
  if (d.idle >= d.grace || cap)
  {
    if (cap && d.backoff_on_cap)
    {
      d.backed_off = true;
      d.idle = 0; // start counting idle frames toward clearing the backoff
    }
    DEV_LOG("{} skip ended: skipped={} idle={} cap={} | prims={} drive={} mdec={} input={}",
             d.name, skipped, d.idle, cap, s_primitives_this_frame,
             CDROM::GetDriveStateName(), MDEC::IsActive(), AnyControllerInput());
    return EndSkip(cap);
  }
  return Event::None;
}

bool IsSkipping()
{
  return s_skip_source != SkipSource::None;
}

u32 LastSkipFrames()
{
  return s_last_skip_frames;
}

bool ShouldAnnounceLastSkip()
{
  return s_show_notifications;
}

void SetShowNotifications(bool enabled)
{
  s_show_notifications = enabled;
}

} // namespace SkipEngine
PATCHEND
mkdir -p 'src/core'
# Add: src/core/skip_engine.h
cat > 'src/core/skip_engine.h' <<'PATCHEND'
#pragma once

#include "common/types.h"
#include <string>

namespace SkipEngine {

void SetEnabled(bool enabled);
bool IsEnabled();

void SetSkipCdLoads(bool enabled);
void SetSkipMemoryCard(bool enabled);

void SetShowNotifications(bool enabled);

void SetCdLoadNiceness(u32 niceness);

enum class Event : u8
{
  None,
  Started,     // a skip region just began (rising edge of the start trigger)
  Stopped,     // the skip region ended normally (stop trigger fired)
  StoppedCap,  // the skip region was force-ended by the max-frame safety cap
};

void SetRulesPath(const std::string& path);

void OnGameChanged(const std::string& serial, const std::string& game_name = {});

const std::string& ActiveRuleName();

u32 ActiveRuleCount();

std::string ActiveRuleNameAt(u32 index);

void SetRuleEnabledAt(u32 index, bool enabled);

void AddOrUpdateRule(const std::string& serial, const std::string& name, const std::string& start,
                     const std::string& stop, u32 cap);

void Reset();

Event Update();

bool IsSkipping();
u32 LastSkipFrames();

bool ShouldAnnounceLastSkip();

} // namespace SkipEngine
PATCHEND
mkdir -p 'src/core'
# Add: src/core/skip_trainer.cpp
cat > 'src/core/skip_trainer.cpp' <<'PATCHEND'
#include "skip_trainer.h"

#include "bus.h"
#include "skip_engine.h"

#include <ctime>
#include <functional>
#include "system.h"

#include "common/log.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <vector>

LOG_CHANNEL(SkipTrainer);

namespace SkipTrainer {
namespace {

constexpr u32 MAX_UNDO_LEVELS = 8;

bool s_enabled = false;
bool s_initialized = false;
bool s_in_window = false;        // "definitely IN-SEQ" mark (positive)
bool s_prev_in_window = false;
bool s_out_window = false;       // "definitely OUT-SEQ" mark (negative / confirmed gameplay)
bool s_prev_out_window = false;
std::string s_serial;
std::string s_state_dir;
u32 s_window_count = 0;          // count of IN-SEQ marks

u32 s_ram = 0;                       // RAM size in bytes
u32 s_nd = 0;                        // dword count
u32 s_pbytes = 0;                    // pointer-candidate bitset size in bytes
u32 s_heap_lo = 0x80010000, s_heap_hi = 0x80200000;

std::vector<u8> s_pcand;            // bitset, 1 bit per dword slot

std::vector<u8> s_in_and, s_in_or;  // AND / OR of in-window frames (per byte)
std::vector<u8> s_out_and, s_out_or;// AND / OR of gameplay frames
bool s_bit_seeded = false;          // at least one in-window frame applied

std::vector<u8> s_gmin, s_gmax;     // gameplay value range (gmin>gmax = unseen)
std::vector<u8> s_imin, s_imax;     // in-window value range (imin>imax = unseen)

bool s_counts_dirty = true;
u32 s_pc = 0, s_bc = 0, s_vc = 0;

struct Snapshot
{
  std::vector<u8> pcand, in_and, in_or, out_and, out_or, gmin, gmax, imin, imax;
  u32 window_count = 0;
  bool bit_seeded = false;
};
std::vector<Snapshot> s_undo_stack;

const char* const BIT_PREFIX = "MNOPQRST"; // rcheevos single-bit memref size prefixes (bit 0..7)

void AllocateForCurrentRam()
{
  s_ram = g_bus.ram_size;
  s_nd = s_ram / 4;
  s_pbytes = (s_nd + 7) / 8;
  s_heap_hi = 0x80000000u + s_ram;

  s_pcand.assign(s_pbytes, 0xFF);
  if ((s_nd & 7) != 0)
    s_pcand[s_pbytes - 1] = static_cast<u8>((1u << (s_nd & 7)) - 1);

  s_in_and.assign(s_ram, 0xFF);
  s_in_or.assign(s_ram, 0);
  s_out_and.assign(s_ram, 0xFF);
  s_out_or.assign(s_ram, 0);
  s_bit_seeded = false;

  s_gmin.assign(s_ram, 0xFF); s_gmax.assign(s_ram, 0);
  s_imin.assign(s_ram, 0xFF); s_imax.assign(s_ram, 0);
  s_counts_dirty = true;
  s_undo_stack.clear();
}

void PushUndoSnapshot()
{
  Snapshot snap;
  snap.pcand = s_pcand;
  snap.in_and = s_in_and; snap.in_or = s_in_or;
  snap.out_and = s_out_and; snap.out_or = s_out_or;
  snap.gmin = s_gmin; snap.gmax = s_gmax; snap.imin = s_imin; snap.imax = s_imax;
  snap.window_count = s_window_count;
  snap.bit_seeded = s_bit_seeded;
  s_undo_stack.push_back(std::move(snap));
  if (s_undo_stack.size() > MAX_UNDO_LEVELS)
    s_undo_stack.erase(s_undo_stack.begin());
}

void ApplyInWindow(const u8* src)
{
  const u32* d = reinterpret_cast<const u32*>(src);
  for (u32 i = 0; i < s_nd; i++)
  {
    const u32 v = d[i];
    if (!(v >= s_heap_lo && v < s_heap_hi))
      s_pcand[i >> 3] &= static_cast<u8>(~(1u << (i & 7)));
  }
  u8* __restrict ia = s_in_and.data();
  u8* __restrict io = s_in_or.data();
  u8* __restrict mn = s_imin.data();
  u8* __restrict mx = s_imax.data();
  for (u32 k = 0; k < s_ram; k++)
  {
    const u8 v = src[k];
    ia[k] &= v;
    io[k] |= v;
    mn[k] = std::min(mn[k], v);
    mx[k] = std::max(mx[k], v);
  }
  s_bit_seeded = true;
  s_counts_dirty = true;
}

void ApplyGameplay(const u8* f)
{
  const u32* d = reinterpret_cast<const u32*>(f);
  for (u32 i = 0; i < s_nd; i++)
  {
    const u32 v = d[i];
    if (v >= s_heap_lo && v < s_heap_hi)
      s_pcand[i >> 3] &= static_cast<u8>(~(1u << (i & 7)));
  }
  u8* __restrict oa = s_out_and.data();
  u8* __restrict oo = s_out_or.data();
  u8* __restrict mn = s_gmin.data();
  u8* __restrict mx = s_gmax.data();
  for (u32 k = 0; k < s_ram; k++)
  {
    const u8 v = f[k];
    oa[k] &= v;
    oo[k] |= v;
    mn[k] = std::min(mn[k], v);
    mx[k] = std::max(mx[k], v);
  }
  s_counts_dirty = true;
}

u32 PtrCount()
{
  u32 n = 0;
  for (u8 b : s_pcand)
    n += static_cast<u32>(__builtin_popcount(b));
  return n;
}

u32 BitCount()
{
  if (!s_bit_seeded)
    return 0;
  u32 n = 0;
  for (u32 k = 0; k < s_ram; k++)
  {
    n += static_cast<u32>(__builtin_popcount(static_cast<u8>(s_in_and[k] & ~s_out_or[k])));
    n += static_cast<u32>(__builtin_popcount(static_cast<u8>((~s_in_or[k]) & s_out_and[k])));
  }
  return n;
}

inline bool ValCandidate(u32 k, u8& g, bool& greater)
{
  if (s_gmin[k] != s_gmax[k])   // not gameplay-constant (also rejects unseen: 255 != 0)
    return false;
  if (s_imin[k] > s_imax[k])    // no in-window samples
    return false;
  g = s_gmin[k];
  if (s_imin[k] > g) { greater = true; return true; }
  if (s_imax[k] < g) { greater = false; return true; }
  return false;
}

u32 ValCount()
{
  u32 n = 0; u8 g; bool gt;
  for (u32 k = 0; k < s_ram; k++)
    if (ValCandidate(k, g, gt)) n++;
  return n;
}

void RefreshCounts()
{
  if (!s_counts_dirty)
    return;
  s_pc = PtrCount();
  s_bc = BitCount();
  s_vc = ValCount();
  s_counts_dirty = false;
}

struct Best
{
  int kind = -1;       // 0 = pointer, 1 = bit, 2 = value
  u32 off = 0;
  int bit = 0;
  bool set_in_region = false;
  u8 vg = 0;           // value-lens gameplay baseline
  bool v_greater = false; // value-lens: region value is > baseline (else <)
};

bool BestCandidate(Best& o)
{
  RefreshCounts();
  const u32 pc = s_pc, bc = s_bc, vc = s_vc;
  u32 best = 0xFFFFFFFFu;
  int kind = -1;
  if (pc > 0 && pc < best) { best = pc; kind = 0; }
  if (vc > 0 && vc < best) { best = vc; kind = 2; }
  if (bc > 0 && bc < best) { best = bc; kind = 1; }
  if (kind < 0)
    return false;

  if (kind == 0)
  {
    for (u32 i = 0; i < s_nd; i++)
      if (s_pcand[i >> 3] & (1u << (i & 7))) { o.kind = 0; o.off = i * 4; return true; }
  }
  else if (kind == 2)
  {
    u8 g; bool gt;
    for (u32 k = 0; k < s_ram; k++)
      if (ValCandidate(k, g, gt)) { o.kind = 2; o.off = k; o.vg = g; o.v_greater = gt; return true; }
  }
  else
  {
    for (u32 k = 0; k < s_ram; k++)
    {
      const u8 setf = static_cast<u8>(s_in_and[k] & ~s_out_or[k]);
      const u8 clrf = static_cast<u8>((~s_in_or[k]) & s_out_and[k]);
      for (int b = 0; b < 8; b++)
      {
        if (setf & (1u << b)) { o.kind = 1; o.off = k; o.bit = b; o.set_in_region = true; return true; }
        if (clrf & (1u << b)) { o.kind = 1; o.off = k; o.bit = b; o.set_in_region = false; return true; }
      }
    }
  }
  return false;
}

std::string StatePath()
{
  if (s_state_dir.empty() || s_serial.empty())
    return {};
  return s_state_dir + "/goose_skiptrainer_" + s_serial + ".cand";
}

void LazyInit()
{
  AllocateForCurrentRam();
  const std::string path = StatePath();
  if (!path.empty())
  {
    if (std::FILE* fp = std::fopen(path.c_str(), "rb"))
    {
      u32 hdr[3] = {};
      if (std::fread(hdr, sizeof(u32), 3, fp) == 3 && hdr[0] == s_nd)
      {
        s_window_count = hdr[1];
        const size_t rd = std::fread(s_pcand.data(), 1, s_pbytes, fp);
        (void)rd;
        INFO_LOG("Resumed pointer-lens state for {} ({} windows)", s_serial, s_window_count);
      }
      std::fclose(fp);
    }
  }
  s_initialized = true;
  s_counts_dirty = true;
  INFO_LOG("Trainer initialized for {}: {} dword slots", s_serial, s_nd);
}

} // namespace

void SetStateDirectory(const std::string& dir)
{
  s_state_dir = dir;
}

void OnGameChanged(const std::string& serial)
{
  Save();
  s_serial = serial;
  s_enabled = false;
  s_in_window = s_prev_in_window = false;
  s_out_window = s_prev_out_window = false;
  s_window_count = 0;
  s_initialized = false;
}

void SetEnabled(bool enabled)
{
  s_enabled = enabled;
  if (!enabled)
  {
    s_in_window = s_prev_in_window = false;
    s_out_window = s_prev_out_window = false;
    Save();
  }
}

bool IsEnabled() { return s_enabled; }
void SetWindowMarking(bool in_window) { s_in_window = in_window; if (in_window) s_out_window = false; }
bool IsWindowMarking() { return s_in_window; }
void SetNegMarking(bool out_window) { s_out_window = out_window; if (out_window) s_in_window = false; }
bool IsNegMarking() { return s_out_window; }

void Update()
{
  if (!s_enabled || !System::IsValid() || !g_bus.ram)
    return;
  if (!s_initialized)
    LazyInit();
  if (s_nd == 0 || g_bus.ram_size != s_ram)
    return;

  const bool in_rise = s_in_window && !s_prev_in_window;
  const bool out_rise = s_out_window && !s_prev_out_window;
  if (in_rise || out_rise)
  {
    PushUndoSnapshot();
    if (in_rise)
      s_window_count++;
  }

  if (s_in_window)
    ApplyInWindow(g_bus.ram);   // marker must hold throughout the sequence
  else if (s_out_window)
    ApplyGameplay(g_bus.ram);   // marker must be absent during confirmed gameplay

  s_prev_in_window = s_in_window;
  s_prev_out_window = s_out_window;
}

void ResetCandidates()
{
  if (s_nd == 0)
    return;
  s_pcand.assign(s_pbytes, 0xFF);
  if ((s_nd & 7) != 0)
    s_pcand[s_pbytes - 1] = static_cast<u8>((1u << (s_nd & 7)) - 1);
  s_in_and.assign(s_ram, 0xFF); s_in_or.assign(s_ram, 0);
  s_out_and.assign(s_ram, 0xFF); s_out_or.assign(s_ram, 0);
  s_gmin.assign(s_ram, 0xFF); s_gmax.assign(s_ram, 0);
  s_imin.assign(s_ram, 0xFF); s_imax.assign(s_ram, 0);
  s_bit_seeded = false;
  s_window_count = 0;
  s_undo_stack.clear();
  s_counts_dirty = true;
  Save();
  INFO_LOG("Trainer candidates reset for {}", s_serial);
}

bool UndoLastWindow()
{
  if (s_undo_stack.empty() || s_undo_stack.back().pcand.size() != s_pcand.size())
    return false;
  const Snapshot& s = s_undo_stack.back();
  s_pcand = s.pcand;
  s_in_and = s.in_and; s_in_or = s.in_or;
  s_out_and = s.out_and; s_out_or = s.out_or;
  s_gmin = s.gmin; s_gmax = s.gmax; s_imin = s.imin; s_imax = s.imax;
  s_window_count = s.window_count;
  s_bit_seeded = s.bit_seeded;
  s_undo_stack.pop_back();
  s_counts_dirty = true;
  Save();
  INFO_LOG("Trainer undo: ptr={} bit={} ({} windows, {} undo levels left)", PtrCount(), BitCount(), s_window_count,
           s_undo_stack.size());
  return true;
}

void Save()
{
  if (!s_initialized || s_nd == 0)
    return;
  const std::string path = StatePath();
  if (path.empty())
    return;
  if (std::FILE* fp = std::fopen(path.c_str(), "wb"))
  {
    const u32 hdr[3] = {s_nd, s_window_count, 0};
    std::fwrite(hdr, sizeof(u32), 3, fp);
    std::fwrite(s_pcand.data(), 1, s_pbytes, fp);
    std::fclose(fp);
  }
}

std::string Report()
{
  if (!s_initialized)
    return "trainer: (waiting for frame)";

  Best bc;
  std::string best = "(no candidates)";
  if (BestCandidate(bc))
  {
    char b[96];
    if (bc.kind == 0)
      std::snprintf(b, sizeof(b), "ptr 0xX%x in heap", bc.off);
    else if (bc.kind == 1)
      std::snprintf(b, sizeof(b), "bit%d @%x =%d", bc.bit, bc.off, bc.set_in_region ? 1 : 0);
    else
      std::snprintf(b, sizeof(b), "val @%x %s%x", bc.off, bc.v_greater ? ">" : "<", bc.vg);
    best = b;
  }

  char buf[192];
  std::snprintf(buf, sizeof(buf), "windows=%u  ptr=%u  bit=%u  val=%u\nbest: %s", s_window_count, s_pc, s_bc, s_vc,
                best.c_str());
  return buf;
}

static void EmitRule(const Best& bc)
{
  char start[96], stop[96];
  const char* lens = "pointer";
  if (bc.kind == 0)
  {
    std::snprintf(start, sizeof(start), "N:0xX%x>=h%x_0xX%x<h%x", bc.off, s_heap_lo, bc.off, s_heap_hi);
    std::snprintf(stop, sizeof(stop), "O:0xX%x<h%x_0xX%x>=h%x", bc.off, s_heap_lo, bc.off, s_heap_hi);
  }
  else if (bc.kind == 1)
  {
    lens = "bit";
    const char p = BIT_PREFIX[bc.bit & 7];
    const int in_v = bc.set_in_region ? 1 : 0;
    std::snprintf(start, sizeof(start), "0x%c%x=%d", p, bc.off, in_v);
    std::snprintf(stop, sizeof(stop), "0x%c%x=%d", p, bc.off, in_v ^ 1);
  }
  else
  {
    lens = "value";
    if (bc.v_greater)
    {
      std::snprintf(start, sizeof(start), "0xH%x>h%x", bc.off, bc.vg);
      std::snprintf(stop, sizeof(stop), "0xH%x<=h%x", bc.off, bc.vg);
    }
    else
    {
      std::snprintf(start, sizeof(start), "0xH%x<h%x", bc.off, bc.vg);
      std::snprintf(stop, sizeof(stop), "0xH%x>=h%x", bc.off, bc.vg);
    }
  }

  SkipEngine::AddOrUpdateRule(s_serial, std::string(), start, stop, 1500);
  INFO_LOG("Committed {} rule for {}", lens, s_serial);
}

bool CommitBestRule()
{
  if (!s_initialized)
    return false;
  Best bc;
  if (!BestCandidate(bc))
    return false;

  EmitRule(bc);
  return true;
}

u32 CommitAllRules()
{
  if (!s_initialized)
    return 0;
  RefreshCounts();

  constexpr u32 MAX_SAVE_ALL_RULES = 30;

  u32 written = 0;

  for (u32 i = 0; i < s_nd && written < MAX_SAVE_ALL_RULES; i++)
  {
    if (s_pcand[i >> 3] & (1u << (i & 7)))
    {
      Best b;
      b.kind = 0;
      b.off = i * 4;
      EmitRule(b);
      written++;
    }
  }

  for (u32 k = 0; k < s_ram && written < MAX_SAVE_ALL_RULES; k++)
  {
    u8 g;
    bool gt;
    if (ValCandidate(k, g, gt))
    {
      Best b;
      b.kind = 2;
      b.off = k;
      b.vg = g;
      b.v_greater = gt;
      EmitRule(b);
      written++;
    }
  }

  for (u32 k = 0; k < s_ram && written < MAX_SAVE_ALL_RULES; k++)
  {
    const u8 setf = static_cast<u8>(s_in_and[k] & ~s_out_or[k]);
    const u8 clrf = static_cast<u8>((~s_in_or[k]) & s_out_and[k]);
    for (int b = 0; b < 8 && written < MAX_SAVE_ALL_RULES; b++)
    {
      if (setf & (1u << b))
      {
        Best r;
        r.kind = 1;
        r.off = k;
        r.bit = b;
        r.set_in_region = true;
        EmitRule(r);
        written++;
      }
      if ((clrf & (1u << b)) && written < MAX_SAVE_ALL_RULES)
      {
        Best r;
        r.kind = 1;
        r.off = k;
        r.bit = b;
        r.set_in_region = false;
        EmitRule(r);
        written++;
      }
    }
  }

  INFO_LOG("Committed {} candidate rule(s) for {}", written, s_serial);
  return written;
}

} // namespace SkipTrainer
PATCHEND
mkdir -p 'src/core'
# Add: src/core/skip_trainer.h
cat > 'src/core/skip_trainer.h' <<'PATCHEND'
#pragma once

#include "common/types.h"
#include <string>

namespace SkipTrainer {

void SetStateDirectory(const std::string& dir);  // where per-game candidate state persists
void OnGameChanged(const std::string& serial);    // load persisted candidates (or start fresh)

void SetEnabled(bool enabled);                     // gate: only runs/learns when enabled
bool IsEnabled();

void SetWindowMarking(bool in_window);             // "definitely IN-SEQ" mark (positive)
bool IsWindowMarking();

void SetNegMarking(bool out_window);               // "definitely OUT-SEQ" mark (negative)
bool IsNegMarking();

void Update();                                     // call once per emulated frame

void ResetCandidates();                            // restart learning for this game (persists)
bool UndoLastWindow();                              // revert the most recent window's narrowing
void Save();                                       // persist candidate state to disk

std::string Report();                              // multi-line live status (both lenses)

bool CommitBestRule();

u32 CommitAllRules();

} // namespace SkipTrainer
PATCHEND
# Modify: src/core/sound_effect_manager.h
ed -s 'src/core/sound_effect_manager.h' <<'PATCHEND'
34a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "sound_effect_manager_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/core'
# Add: src/core/sound_effect_manager_libretro.h
cat > 'src/core/sound_effect_manager_libretro.h' <<'PATCHEND'
#pragma once

namespace SoundEffectManager {
inline bool IsInitialized() { return false; }
inline void Initialize() {}
inline void EnsureInitialized() {}
inline void Shutdown() {}
inline void UpdateSettings() {}
inline void PlayGateSound() {}
inline void StopGateSound() {}
} // namespace SoundEffectManager
PATCHEND
# Modify: src/core/spu.cpp
ed -s 'src/core/spu.cpp' <<'PATCHEND'
3167a

#endif
.
2864a
#ifdef __LIBRETRO__
  return;
#else

.
29a
#endif
.
28a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/system.cpp
ed -s 'src/core/system.cpp' <<'PATCHEND'
6379,6396d
6378a

  if (gte_ar == DisplayAspectRatio::Auto())
    gte_ar = DisplayAspectRatio{16, 9};
  // else: explicit AR passed through → GTE correction for that ratio
.
6376,6377d
6375a
    GTE::SetAspectRatio(DisplayAspectRatio::Auto());
    return;
.
6372,6374d
6371a

  // No GTE correction without widescreen hack, for PAR 1:1, or for Stretch
  // (Stretch is delegated to the frontend's video settings in the libretro build).
  if (!g_settings.gpu_widescreen_hack || gte_ar == DisplayAspectRatio::PAR1_1() ||
      gte_ar == DisplayAspectRatio::Stretch())
.
6161,6163d
6160a
        ret = get_filename_card_path();
.
6145,6147d
6144a
        ret = get_filename_card_path();
.
6138a
  // Per-game key missing (gamedb miss): use the game filename, not the shared card.
  const auto get_filename_card_path = [slot, &message_key]() -> std::string {
    const std::string_view file_title(Path::GetFileTitle(s_state.running_game_path));
    if (file_title.empty())
    {
      Host::AddIconOSDMessage(OSDMessageType::Info, message_key, ICON_PF_MEMORY_CARD, get_message_title(slot),
                              get_shared_card_message());
      return g_settings.GetSharedMemoryCardPath(slot);
    }

    Host::RemoveKeyedOSDMessage(message_key);
    return g_settings.GetGameMemoryCardPath(Path::SanitizeFileName(file_title), slot);
  };

.
5926a
#endif
.
5925a
#endif
.
5906a
#ifndef __LIBRETRO__
.
5902a
#endif
.
5885a
#ifndef __LIBRETRO__
.
5881a
#endif
.
5827a
#ifdef __LIBRETRO__
  return false;
#else
.
5823a
#endif
.
5791a
#ifdef __LIBRETRO__
  return false;
#else
.
5777a
#ifndef __LIBRETRO__
.
5735a
#endif
.
5715a
#ifndef __LIBRETRO__
.
5714a
#endif
.
5636a
#ifndef __LIBRETRO__
.
5619a
bool System::IsMemoryCardFastForwarding()
{
  return (s_state.memory_card_fast_forward_frames > 0);
}

.
4806a

      // The runahead bridge's snapshot textures are sized to the VRAM render target; a resolution,
      // MSAA, or other framebuffer-affecting change invalidates them. Drop them so the libretro
      // bridge re-allocates at the new geometry on its next save (avoids a size-mismatch on load).
      FreeRunaheadBridge();
.
4484a
}

std::string System::GetMediaSubImagePath(u32 index)
{
  const CDImage* cdi = CDROM::GetMedia();
  if (!cdi)
    return {};

  return cdi->GetSubImagePath(index);
.
4251a
void System::EjectDisc()
{
  ClearMemorySaveStates(true, true);
  CDROM::SetLidState(true, true);
}

.
3576a
bool System::LoadStateDataFromBuffer(std::span<const u8> data, u32 version, Error* error, bool update_display)
{
  if (IsShutdown()) [[unlikely]]
  {
    Error::SetStringView(error, "System is invalid.");
    return false;
  }

  StateWrapper sw(data, StateWrapper::Mode::Read, version);
  if (!DoState(sw, update_display))
  {
    Error::SetStringView(error, "Save state stream is corrupted.");
    return false;
  }

  Cheats::ApplyAllOnDisableCodes();

  InterruptExecution();

  PerformanceCounters::Reset();
  ResetThrottler();

  if (update_display)
    GPU::UpdateDisplay(true);

  return true;
}

.
2807a
}

// Dedicated, random-access memory-state ring for the libretro single-instance runahead bridge.
// Kept separate from the rewind/runahead ring above so the two never contend for slots or lifetime.
namespace {
std::vector<System::MemorySaveState> s_runahead_bridge_states;
size_t s_runahead_bridge_state_size = 0;
} // namespace

u32 System::AllocateRunaheadBridgeSlots(u32 slots)
{
  const size_t required_size = GetMaxMemorySaveStateSize(
    g_settings.cpu_enable_8mb_ram, CPU::PGXP::ShouldSavePGXPState(), g_settings.gpu_texture_cache);

  if (s_runahead_bridge_states.size() == slots && s_runahead_bridge_state_size == required_size)
    return slots;

  FreeRunaheadBridge();

  s_runahead_bridge_states.resize(slots);
  for (MemorySaveState& mss : s_runahead_bridge_states)
  {
    mss.state_size = 0;
    mss.state_data.resize(required_size);
  }

  Error error;
  const size_t allocated_slots =
    GPUBackend::AllocateMemorySaveStates(s_runahead_bridge_states, &error, true);
  if (allocated_slots == 0)
  {
    ERROR_LOG("Failed to allocate {} runahead bridge states: {}", slots, error.GetDescription());
    FreeRunaheadBridge();
    return 0;
  }

  if (allocated_slots < slots)
  {
    WARNING_LOG("Clamping runahead bridge from {} to {} states after GPU allocation failed: {}", slots,
                allocated_slots, error.GetDescription());
    s_runahead_bridge_states.resize(allocated_slots);
  }

  s_runahead_bridge_state_size = required_size;
  return static_cast<u32>(allocated_slots);
}

bool System::SaveRunaheadBridgeSlot(u32 slot)
{
  if (slot >= s_runahead_bridge_states.size() || !IsValid())
    return false;

  SaveMemoryState(s_runahead_bridge_states[slot]);
  return true;
}

bool System::LoadRunaheadBridgeSlot(u32 slot)
{
  if (slot >= s_runahead_bridge_states.size() || !IsValid() || s_runahead_bridge_states[slot].state_size == 0)
    return false;

  LoadMemoryState(s_runahead_bridge_states[slot], false);
  return true;
}

void System::FreeRunaheadBridge()
{
  if (s_runahead_bridge_states.empty())
  {
    s_runahead_bridge_state_size = 0;
    return;
  }

  std::vector<GPUTexture*> textures;
  bool video_thread_synced = false;
  for (MemorySaveState& mss : s_runahead_bridge_states)
  {
    if (mss.vram_texture && !video_thread_synced)
    {
      video_thread_synced = true;
      VideoThread::SyncThread(true);
    }
    if (mss.vram_texture)
      textures.push_back(mss.vram_texture.release());

    mss.gpu_state_data.deallocate();
    mss.gpu_state_size = 0;
    mss.state_data.deallocate();
    mss.state_size = 0;
  }

  if (!textures.empty())
  {
    VideoThread::RunOnThread([textures = std::move(textures)]() mutable {
      for (GPUTexture* texture : textures)
        delete texture;
    });
  }

  s_runahead_bridge_states.clear();
  s_runahead_bridge_state_size = 0;
.
2724d
2723a
  if (GPUBackend::AllocateMemorySaveStates(s_state.memory_save_states, &error) != s_state.memory_save_states.size())
.
2519a
  RecordInternalFrameTime();

.
2517a
void System::RecordInternalFrameTime()
{
  const GlobalTicks now = GetGlobalTickCounter();

  if (s_state.internal_frame_tick_count > 0)
  {
    const GlobalTicks last =
      s_state.internal_frame_ticks[(s_state.internal_frame_tick_head + INTERNAL_FPS_SAMPLES - 1) %
                                   INTERNAL_FPS_SAMPLES];

    // A backwards or absurdly long jump means the clock, not the game, moved: a reset, a state
    // load, or a screen that simply was not being redrawn. Restart the window instead of
    // averaging across the discontinuity. One console second is two orders of magnitude beyond
    // any real flip interval, so nothing playable trips this.
    if (now < last || (now - last) > static_cast<u64>(s_state.ticks_per_second))
      s_state.internal_frame_tick_count = 0;
  }

  s_state.internal_frame_ticks[s_state.internal_frame_tick_head] = now;
  s_state.internal_frame_tick_head = (s_state.internal_frame_tick_head + 1) % INTERNAL_FPS_SAMPLES;
  s_state.internal_frame_tick_count =
    std::min<u32>(s_state.internal_frame_tick_count + 1, INTERNAL_FPS_SAMPLES);
}

.
2283d
2282a
    ((is_duplicate_frame || (s_state.throttler_enabled && !s_state.optimal_frame_pacing &&
                             current_time > s_state.next_frame_time &&
.
2030a
  FreeRunaheadBridge();
.
1940a
#endif
.
1937a
#ifndef __LIBRETRO__
.
1603a

#ifdef __LIBRETRO__
  // Only the state change is needed — the full pause/resume machinery is harmful per-frame.
  return;
#endif

.
1492a
#endif
.
1489a
#ifdef __LIBRETRO__
  return nullptr;
#else
.
1484a
#endif
.
1416a
#ifdef __LIBRETRO__
  sif->ClearContentsAndDirty(true);
  return false;
#else
.
1033a
  FreeRunaheadBridge();
.
532a
}

float System::GetInternalFPS()
{
  // Average over the flips still in the window. Both ends are emulated CPU timestamps, and
  // ticks_per_second tracks the overclock, so the quotient is console-relative regardless of how
  // fast (or in what sized chunks) the host is actually running the emulation.
  const u32 samples = s_state.internal_frame_tick_count;
  if (samples < 2)
    return 0.0f;

  const u32 newest_index = (s_state.internal_frame_tick_head + INTERNAL_FPS_SAMPLES - 1) % INTERNAL_FPS_SAMPLES;
  const u32 oldest_index = (s_state.internal_frame_tick_head + INTERNAL_FPS_SAMPLES - samples) % INTERNAL_FPS_SAMPLES;
  const GlobalTicks newest = s_state.internal_frame_ticks[newest_index];
  const GlobalTicks oldest = s_state.internal_frame_ticks[oldest_index];

  u64 span = newest - oldest;
  u32 intervals = samples - 1;

  // Count the frame currently on screen as well once it has outstayed the running average,
  // otherwise a game that stops flipping (paused, or a static load screen) would report its last
  // rate forever. The two expressions are equal at the crossover, so the reading decays smoothly.
  const GlobalTicks now = GetGlobalTickCounter();
  const u64 pending = (now > newest) ? (now - newest) : 0;
  if (pending * intervals > span)
  {
    span += pending;
    intervals++;
  }

  if (span == 0) [[unlikely]]
    return 0.0f;

  return static_cast<float>((static_cast<double>(intervals) * static_cast<double>(s_state.ticks_per_second)) /
                            static_cast<double>(span));
.
240a

  // Emulated timestamp of the last INTERNAL_FPS_SAMPLES display-buffer flips, newest at
  // (internal_frame_tick_head - 1). See GetInternalFPS().
  std::array<GlobalTicks, INTERNAL_FPS_SAMPLES> internal_frame_ticks = {};
  u32 internal_frame_tick_head = 0;
  u32 internal_frame_tick_count = 0;
.
232a

/// Number of display-buffer flips kept in the internal (PSX-side) frame rate window. 16 flips is
/// ~0.27s of console time at 60Hz — steady enough to read, short enough to track rate changes.
constexpr u32 INTERNAL_FPS_SAMPLES = 16;
.
231a
static void RecordInternalFrameTime();

.
173a
#ifdef __LIBRETRO__
static bool StartMediaCapture(MediaCaptureMode mode, std::string path, u32 video_width, u32 video_height)
{
  return false;
}

static void StopMediaCapture(std::unique_ptr<MediaCapture> cap)
{
}
#endif

.
28d
wq
PATCHEND
# Modify: src/core/system.h
ed -s 'src/core/system.h' <<'PATCHEND'
483a
u32 AllocateRunaheadBridgeSlots(u32 slots);
bool SaveRunaheadBridgeSlot(u32 slot);
bool LoadRunaheadBridgeSlot(u32 slot);
void FreeRunaheadBridge();

.
457a
#endif
.
445a
#ifdef __LIBRETRO__
inline std::string GetNewCapturePath(const std::string&, const std::string_view, CaptureFileNameFormat,
                                     std::string_view) { return {}; }
inline std::string GetNewMediaCapturePath(const std::string_view title, const std::string_view container)
{
  return {};
}

/// Current media capture (if active).
inline MediaCapture* GetMediaCapture()
{
  return nullptr;
}

/// Media capture (video and/or audio). If no path is provided, one will be generated automatically.
inline bool StartMediaCapture(MediaCaptureMode mode, std::string path = {})
{
  return false;
}

inline void StopMediaCapture()
{
}
#else
.
363a

std::string GetMediaSubImagePath(u32 index);
.
362d
351a
void EjectDisc();
.
312a
bool LoadStateDataFromBuffer(std::span<const u8> data, u32 version, Error* error, bool update_display);
.
243a
float GetInternalFPS();

bool IsMemoryCardFastForwarding();

.
wq
PATCHEND
# Modify: src/core/timers.cpp
ed -s 'src/core/timers.cpp' <<'PATCHEND'
749a

#endif
.
691a
#ifdef __LIBRETRO__
  return;
#else

.
16a
#endif
.
15a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/core/types.h
ed -s 'src/core/types.h' <<'PATCHEND'
374a
  Autox2,
  NTSCx2,
  PALx2,

.
75a
#endif
#ifdef __SWITCH__
  HardwareDeko3D,
.
wq
PATCHEND
# Modify: src/core/video_presenter.cpp
ed -s 'src/core/video_presenter.cpp' <<'PATCHEND'
1884s/^  //
1923,1925s/^  //
1927,1934s/^  //
1936,1941d
1926d
1896,1922d
1889d
1888a
}

void VideoPresenter::ReloadPostProcessingSettings(bool display, bool internal, bool reload_shaders)
{
  if (!display)
    return;
.
1877,1883d
1839,1874d
1739a
#endif
.
1572a
#ifdef __LIBRETRO__
  return true;
#else
.
1357,1358d
1253d
1252a
      GL_INS("Deinterlacing disabled/progressive, displaying field texture");
.
1251a
    case DisplayDeinterlacingMode::Progressive:
.
1216a
#endif
.
1191a
#ifndef __LIBRETRO__
.
1053,1164d
746,807d
690,725d
607d
595d
585d
584a
}

void VideoPresenter::SetDisplayDisabled()
{
  s_locals.display_texture = nullptr;
  s_locals.display_texture_rect = GSVector4i::zero();
.
533d
532a
        }
        WARNING_LOG("VP: FastMAD pipeline created at {}", (void*)s_locals.deinterlace_pipeline.get());
.
531d
530a
        if (!(s_locals.deinterlace_pipeline = g_gpu_device->CreatePipeline(plconfig, error))) {
          ERROR_LOG("VP: FastMAD pipeline create FAILED");
.
526d
525a
        }
        WARNING_LOG("VP: FastMAD shader compiled, creating pipeline");
.
524d
523a
        if (!fso) {
          ERROR_LOG("VP: FastMAD shader compile FAILED");
.
520a
        WARNING_LOG("VP: Adaptive deinterlace pipeline init: compiling FastMAD shader");
.
317a
    INFO_LOG("VP: passthrough vertex shader {}", vso ? "OK" : "FAILED");
.
315a
    INFO_LOG("VP: compiling passthrough vertex shader...");
.
296a
  WARNING_LOG("VP: CompileDisplayPipelines display={} deinterlace={} chroma_smoothing={} mode={}",
              display, deinterlace, chroma_smoothing, (int)g_gpu_settings.display_deinterlacing_mode);
.
256,257d
233,234d
232a
  s_locals.initialized = false;
.
226,227d
225a
  s_locals.initialized = true;
  INFO_LOG("VP: Initialize done");
.
224a
  INFO_LOG("VP: CompileDisplayPipelines done");
.
221a
    ERROR_LOG("VP: CompileDisplayPipelines failed: {}", error->GetDescription());
.
219a
  INFO_LOG("VP: CompileDisplayPipelines...");
.
218a
  INFO_LOG("VP: LoadOverlaySettings done");
.
216a
  INFO_LOG("VP: LoadOverlaySettings...");
.
206d
205a
  return s_locals.initialized;
.
192,196d
188a
bool VideoPresenter::HasDisplayTexture()
{
  return s_locals.display_texture != nullptr;
}

.
183a
const GSVector4i& VideoPresenter::GetVideoActiveRect()
{
  return s_locals.video_active_rect;
}

.
168d
130d
111a
  bool initialized = false;
.
80,81d
69,74d
12d
7,8d
wq
PATCHEND
# Modify: src/core/video_presenter.h
ed -s 'src/core/video_presenter.h' <<'PATCHEND'
111a
#endif
.
109a
#ifdef __LIBRETRO__
inline void FrameDoneOnVideoThread(u32) {}
#else
.
62a
#endif
.
61a
#ifdef __LIBRETRO__
inline void SendDisplayToMediaCapture(MediaCapture* cap)
{
}
#else
.
46a
void SetDisplayDisabled();
.
31a
const GSVector4i& GetVideoActiveRect();
.
wq
PATCHEND
# Modify: src/core/video_thread.cpp
ed -s 'src/core/video_thread.cpp' <<'PATCHEND'
295,297s/^/  /
1182,1183s/^/  /
1185,1191s/^/  /
1196s/^  //
1565,1569d
1341,1342d
1193,1195d
1191a
    }
    else
    {
      Error error;
      if (!s_state.gpu_backend->UpdateSettings(old_settings, &error)) [[unlikely]]
      {
        ReportFatalErrorAndShutdown(fmt::format("Failed to update settings: {}", error.GetDescription()));
        return;
      }
    }
.
1181a
    if (g_gpu_device)
    {
.
1172,1179d
1100d
1099a
  if (g_gpu_device && g_gpu_device->HasMainSwapChain())
.
1080,1082d
1058a
  } // end non-libretro-sw path
.
969a
#ifdef __LIBRETRO__
  if (cmd->renderer.has_value() && cmd->renderer.value() == GPURenderer::Software)
  {
    s_state.gpu_backend = GPUBackend::CreateSoftwareBackend();
    Error local_error;
    if (s_state.gpu_backend->Initialize(cmd->upload_vram, &local_error))
    {
      *cmd->out_result = VideoThreadReconfigureCommand::Result::Success;
      *cmd->out_created_renderer = GPURenderer::Software;
    }
    else
    {
      ERROR_LOG("Failed to create software renderer: {}", local_error.GetDescription());
      s_state.gpu_backend.reset();
      *cmd->out_result = VideoThreadReconfigureCommand::Result::Failed;
      *cmd->out_created_renderer = GPURenderer::Count;
      if (cmd->error_ptr)
        *cmd->error_ptr = std::move(local_error);
    }
  }
  else
#endif
  {
.
881,882d
835,844d
807a
#endif
.
797a
#ifndef __LIBRETRO__
.
796a
#endif
.
777a
#ifndef __LIBRETRO__
.
666a
#endif
.
638a
#ifndef __LIBRETRO__
.
297a
    }
.
294a
    if (cmd->type != VideoThreadCommandType::Shutdown)
    {
.
38a
#endif
.
37a
#ifndef __LIBRETRO__
.
24d
11d
6d
wq
PATCHEND
# Modify: src/core/video_thread.h
ed -s 'src/core/video_thread.h' <<'PATCHEND'
110a

namespace Host {

std::optional<WindowInfo> AcquireRenderWindow(RenderAPI render_api, bool fullscreen, bool exclusive_fullscreen,
                                              Error* error);

WindowInfoType GetRenderWindowInfoType();

void ReleaseRenderWindow();

bool CanChangeFullscreenMode(bool new_fullscreen_state);

#ifdef __LIBRETRO__
inline void OnVideoThreadRunIdleChanged(bool) {}
inline bool SetScreensaverInhibit(bool, Error*) { return true; }
#else
void OnVideoThreadRunIdleChanged(bool is_active);

bool SetScreensaverInhibit(bool inhibit, Error* error);
#endif

} // namespace Host
.
46a
#endif
.
43a
#ifdef __LIBRETRO__
inline bool StartFullscreenUI(bool fullscreen, Error* error)
{
  return false;
}

inline bool IsFullscreenUIRequested()
{
  return false;
}

inline void StopFullscreenUI()
{
}
#else
.
wq
PATCHEND
# Modify: src/duckstation-qt/consolesettingswidget.ui
ed -s 'src/duckstation-qt/consolesettingswidget.ui' <<'PATCHEND'
143s/1/2/
wq
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/CMakeLists.txt
cat > 'src/goosestation-libretro/CMakeLists.txt' <<'PATCHEND'
if(SWITCH)
  add_library(goosestation_libretro STATIC
    main.cpp
  )
else()
  add_library(goosestation_libretro SHARED
    main.cpp
  )
endif()

set_target_properties(goosestation_libretro PROPERTIES
  OUTPUT_NAME "goosestation_libretro"
  PREFIX ""
  C_VISIBILITY_PRESET hidden
  CXX_VISIBILITY_PRESET hidden
)

# Android launchers boot cores by the "_libretro_android" filename convention.
if(ANDROID)
  set_target_properties(goosestation_libretro PROPERTIES OUTPUT_NAME "goosestation_libretro_android")
endif()

# LIBRETRO_HEADERS_DIR: path containing libretro.h, libretro_vulkan.h, etc.
# Defaults to current source dir for local dev; ebuild overrides to packaging/libretro/.
if(NOT DEFINED LIBRETRO_HEADERS_DIR)
  set(LIBRETRO_HEADERS_DIR "${CMAKE_CURRENT_SOURCE_DIR}")
endif()

target_include_directories(goosestation_libretro PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/.."
  "${CMAKE_CURRENT_SOURCE_DIR}"
  "${LIBRETRO_HEADERS_DIR}"
)

target_link_libraries(goosestation_libretro PRIVATE core common scmversion glad)
target_compile_definitions(goosestation_libretro PRIVATE "__LIBRETRO__=1")

# Upstream short SHA, stamped into library_version (main.cpp).
# Builders/packagers pass -DGOOSE_UPSTREAM_ID=<short-sha> from their upstream
# pin; left unset, version.h falls back to "dev".
if(GOOSE_UPSTREAM_ID)
  target_compile_definitions(goosestation_libretro PRIVATE "GOOSE_UPSTREAM_ID=\"${GOOSE_UPSTREAM_ID}\"")
endif()

# Embed the compressed game database. GameDatabase loads gamedb.yaml and
# discsets.yaml through Host::ReadResourceFile; main.cpp serves these from the
# embedded blobs so the core stays a self-contained binary.
find_program(ZSTD_EXECUTABLE zstd REQUIRED)
set(GAMEDB_YAML "${CMAKE_SOURCE_DIR}/data/resources/gamedb.yaml")
set(DISCSETS_YAML "${CMAKE_SOURCE_DIR}/data/resources/discsets.yaml")
set(EMBEDDED_GAMEDB_CPP "${CMAKE_CURRENT_BINARY_DIR}/embedded_gamedb.cpp")
add_custom_command(
  OUTPUT "${EMBEDDED_GAMEDB_CPP}"
  COMMAND "${ZSTD_EXECUTABLE}" -19 -q -f -o gamedb.yaml.zst "${GAMEDB_YAML}"
  COMMAND "${ZSTD_EXECUTABLE}" -19 -q -f -o discsets.yaml.zst "${DISCSETS_YAML}"
  COMMAND "${CMAKE_COMMAND}"
    "-DGAMEDB_YAML=${GAMEDB_YAML}"
    "-DDISCSETS_YAML=${DISCSETS_YAML}"
    "-DGAMEDB_ZST=${CMAKE_CURRENT_BINARY_DIR}/gamedb.yaml.zst"
    "-DDISCSETS_ZST=${CMAKE_CURRENT_BINARY_DIR}/discsets.yaml.zst"
    "-DOUTPUT=${EMBEDDED_GAMEDB_CPP}"
    -P "${CMAKE_SOURCE_DIR}/cmake/embed_gamedb.cmake"
  WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
  DEPENDS "${GAMEDB_YAML}" "${DISCSETS_YAML}" "${CMAKE_SOURCE_DIR}/cmake/embed_gamedb.cmake"
  COMMENT "Embedding compressed game database"
)
target_sources(goosestation_libretro PRIVATE "${EMBEDDED_GAMEDB_CPP}")

# Skip engine + trainer: sources live under src/core/, compiled here so the upstream
# src/core/CMakeLists.txt needs no edits.
target_link_libraries(goosestation_libretro PRIVATE rapidyaml rcheevos)
target_sources(goosestation_libretro PRIVATE
  "${CMAKE_SOURCE_DIR}/src/core/skip_engine.cpp"
  "${CMAKE_SOURCE_DIR}/src/core/skip_trainer.cpp"
)

# Embed the default skip rules (data/resources/skip_rules.yaml -> g_default_skip_yaml).
set(SKIP_RULES_YAML "${CMAKE_SOURCE_DIR}/data/resources/skip_rules.yaml")
set(EMBEDDED_SKIP_RULES_CPP "${CMAKE_CURRENT_BINARY_DIR}/embedded_skip_rules.cpp")
add_custom_command(
  OUTPUT "${EMBEDDED_SKIP_RULES_CPP}"
  COMMAND "${CMAKE_COMMAND}"
    "-DSKIP_RULES_YAML=${SKIP_RULES_YAML}"
    "-DOUTPUT=${EMBEDDED_SKIP_RULES_CPP}"
    -P "${CMAKE_SOURCE_DIR}/cmake/embed_skip_rules.cmake"
  DEPENDS "${SKIP_RULES_YAML}" "${CMAKE_SOURCE_DIR}/cmake/embed_skip_rules.cmake"
  COMMENT "Embedding skip engine default rules"
)
target_sources(goosestation_libretro PRIVATE "${EMBEDDED_SKIP_RULES_CPP}")

set_source_files_properties(
  "${CMAKE_SOURCE_DIR}/src/common/fastjmp.cpp"
  DIRECTORY "${CMAKE_SOURCE_DIR}/src/common"
  PROPERTIES COMPILE_OPTIONS "-fno-lto"
)

# Position-independent code for shared library
set_target_properties(goosestation_libretro PROPERTIES POSITION_INDEPENDENT_CODE ON)

# Hide all symbols except retro_* to avoid collisions with libvulkan etc.
# PE/COFF doesn't use version scripts; on Windows RETRO_API uses dllexport.
if(APPLE)
  target_link_options(goosestation_libretro PRIVATE
    "LINKER:-exported_symbols_list,${CMAKE_CURRENT_SOURCE_DIR}/link.exp"
  )
elseif(SWITCH)
  # Static archive — RetroArch HBL build links it; no linker script here.
elseif(NOT WIN32)
  target_link_options(goosestation_libretro PRIVATE
    "LINKER:--version-script=${CMAKE_CURRENT_SOURCE_DIR}/link.T"
    "LINKER:--no-undefined"
  )
endif()

# mingw: bake gcc/c++/pthread runtimes into the DLL so it doesn't need
# libgcc_s_seh-1.dll / libstdc++-6.dll / libwinpthread-1.dll alongside.
if(WIN32 AND NOT MSVC)
  target_link_options(goosestation_libretro PRIVATE
    -static-libgcc -static-libstdc++
    "LINKER:-Bstatic,--whole-archive,-lwinpthread,--no-whole-archive,-Bdynamic"
  )
endif()
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/input_source_stubs.cpp
cat > 'src/goosestation-libretro/input_source_stubs.cpp' <<'PATCHEND'

#include "util/input_source.h"
#include <memory>

std::unique_ptr<InputSource> InputSource::CreateSDLSource()
{
  return nullptr;
}

void InputSource::CopySDLSourceSettings(SettingsInterface* dest_si, const SettingsInterface& src_si)
{
}
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/libretro.h
cat > 'src/goosestation-libretro/libretro.h' <<'PATCHEND'
/*!
 * libretro.h is a simple API that allows for the creation of games and emulators.
 *
 * @file libretro.h
 * @version 1
 * @author libretro
 * @copyright Copyright (C) 2010-2024 The RetroArch team
 *
 * @paragraph LICENSE
 * The following license statement only applies to this libretro API header (libretro.h).
 *
 * Copyright (C) 2010-2024 The RetroArch team
 *
 * Permission is hereby granted, free of charge,
 * to any person obtaining a copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation the rights to
 * use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 * and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
 * INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 * WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

#ifndef LIBRETRO_H__
#define LIBRETRO_H__

#include <stdint.h>
#include <stddef.h>
#include <limits.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifndef __cplusplus
#if defined(_MSC_VER) && _MSC_VER < 1800 && !defined(SN_TARGET_PS3)
#define bool unsigned char
#define true 1
#define false 0
#else
#include <stdbool.h>
#endif
#endif

#ifndef RETRO_CALLCONV
#  if defined(__GNUC__) && defined(__i386__) && !defined(__x86_64__)
#    define RETRO_CALLCONV __attribute__((cdecl))
#  elif defined(_MSC_VER) && defined(_M_X86) && !defined(_M_X64)
#    define RETRO_CALLCONV __cdecl
#  else
#    define RETRO_CALLCONV /* all other platforms only have one calling convention each */
#  endif
#endif

#ifndef RETRO_API
#  if defined(_WIN32) || defined(__CYGWIN__) || defined(__MINGW32__)
#    ifdef RETRO_IMPORT_SYMBOLS
#      ifdef __GNUC__
#        define RETRO_API RETRO_CALLCONV __attribute__((__dllimport__))
#      else
#        define RETRO_API RETRO_CALLCONV __declspec(dllimport)
#      endif
#    else
#      ifdef __GNUC__
#        define RETRO_API RETRO_CALLCONV __attribute__((__dllexport__))
#      else
#        define RETRO_API RETRO_CALLCONV __declspec(dllexport)
#      endif
#    endif
#  else
#      if defined(__GNUC__) && __GNUC__ >= 4
#        define RETRO_API RETRO_CALLCONV __attribute__((__visibility__("default")))
#      else
#        define RETRO_API RETRO_CALLCONV
#      endif
#  endif
#endif

#define RETRO_API_VERSION         1


#define RETRO_DEVICE_TYPE_SHIFT         8
#define RETRO_DEVICE_MASK               ((1 << RETRO_DEVICE_TYPE_SHIFT) - 1)

#define RETRO_DEVICE_SUBCLASS(base, id) (((id + 1) << RETRO_DEVICE_TYPE_SHIFT) | base)


#define RETRO_DEVICE_NONE         0

#define RETRO_DEVICE_JOYPAD       1

#define RETRO_DEVICE_MOUSE        2

#define RETRO_DEVICE_KEYBOARD     3

#define RETRO_DEVICE_LIGHTGUN     4

#define RETRO_DEVICE_ANALOG       5

#define RETRO_DEVICE_POINTER      6



#define RETRO_DEVICE_ID_JOYPAD_B        0

#define RETRO_DEVICE_ID_JOYPAD_Y        1

#define RETRO_DEVICE_ID_JOYPAD_SELECT   2

#define RETRO_DEVICE_ID_JOYPAD_START    3

#define RETRO_DEVICE_ID_JOYPAD_UP       4

#define RETRO_DEVICE_ID_JOYPAD_DOWN     5

#define RETRO_DEVICE_ID_JOYPAD_LEFT     6

#define RETRO_DEVICE_ID_JOYPAD_RIGHT    7

#define RETRO_DEVICE_ID_JOYPAD_A        8

#define RETRO_DEVICE_ID_JOYPAD_X        9

#define RETRO_DEVICE_ID_JOYPAD_L       10

#define RETRO_DEVICE_ID_JOYPAD_R       11

#define RETRO_DEVICE_ID_JOYPAD_L2      12

#define RETRO_DEVICE_ID_JOYPAD_R2      13

#define RETRO_DEVICE_ID_JOYPAD_L3      14

#define RETRO_DEVICE_ID_JOYPAD_R3      15

#define RETRO_DEVICE_ID_JOYPAD_MASK    256



#define RETRO_DEVICE_INDEX_ANALOG_LEFT       0
#define RETRO_DEVICE_INDEX_ANALOG_RIGHT      1
#define RETRO_DEVICE_INDEX_ANALOG_BUTTON     2
#define RETRO_DEVICE_ID_ANALOG_X             0
#define RETRO_DEVICE_ID_ANALOG_Y             1


#define RETRO_DEVICE_ID_MOUSE_X                0
#define RETRO_DEVICE_ID_MOUSE_Y                1
#define RETRO_DEVICE_ID_MOUSE_LEFT             2
#define RETRO_DEVICE_ID_MOUSE_RIGHT            3
#define RETRO_DEVICE_ID_MOUSE_WHEELUP          4
#define RETRO_DEVICE_ID_MOUSE_WHEELDOWN        5
#define RETRO_DEVICE_ID_MOUSE_MIDDLE           6
#define RETRO_DEVICE_ID_MOUSE_HORIZ_WHEELUP    7
#define RETRO_DEVICE_ID_MOUSE_HORIZ_WHEELDOWN  8
#define RETRO_DEVICE_ID_MOUSE_BUTTON_4         9
#define RETRO_DEVICE_ID_MOUSE_BUTTON_5         10

#define RETRO_DEVICE_ID_LIGHTGUN_SCREEN_X        13 /*Absolute Position*/
#define RETRO_DEVICE_ID_LIGHTGUN_SCREEN_Y        14 /*Absolute Position*/
#define RETRO_DEVICE_ID_LIGHTGUN_IS_OFFSCREEN    15 /*Status Check*/
#define RETRO_DEVICE_ID_LIGHTGUN_TRIGGER          2
#define RETRO_DEVICE_ID_LIGHTGUN_RELOAD          16 /*Forced off-screen shot*/
#define RETRO_DEVICE_ID_LIGHTGUN_AUX_A            3
#define RETRO_DEVICE_ID_LIGHTGUN_AUX_B            4
#define RETRO_DEVICE_ID_LIGHTGUN_START            6
#define RETRO_DEVICE_ID_LIGHTGUN_SELECT           7
#define RETRO_DEVICE_ID_LIGHTGUN_AUX_C            8
#define RETRO_DEVICE_ID_LIGHTGUN_DPAD_UP          9
#define RETRO_DEVICE_ID_LIGHTGUN_DPAD_DOWN       10
#define RETRO_DEVICE_ID_LIGHTGUN_DPAD_LEFT       11
#define RETRO_DEVICE_ID_LIGHTGUN_DPAD_RIGHT      12
#define RETRO_DEVICE_ID_LIGHTGUN_X                0 /*Relative Position*/
#define RETRO_DEVICE_ID_LIGHTGUN_Y                1 /*Relative Position*/
#define RETRO_DEVICE_ID_LIGHTGUN_CURSOR           3 /*Use Aux:A instead*/
#define RETRO_DEVICE_ID_LIGHTGUN_TURBO            4 /*Use Aux:B instead*/
#define RETRO_DEVICE_ID_LIGHTGUN_PAUSE            5 /*Use Start instead*/

#define RETRO_DEVICE_ID_POINTER_X             0
#define RETRO_DEVICE_ID_POINTER_Y             1
#define RETRO_DEVICE_ID_POINTER_PRESSED       2
#define RETRO_DEVICE_ID_POINTER_COUNT         3
#define RETRO_DEVICE_ID_POINTER_IS_OFFSCREEN 15

#define RETRO_REGION_NTSC  0
#define RETRO_REGION_PAL   1

enum retro_language
{
   RETRO_LANGUAGE_ENGLISH             = 0,
   RETRO_LANGUAGE_JAPANESE            = 1,
   RETRO_LANGUAGE_FRENCH              = 2,
   RETRO_LANGUAGE_SPANISH             = 3,
   RETRO_LANGUAGE_GERMAN              = 4,
   RETRO_LANGUAGE_ITALIAN             = 5,
   RETRO_LANGUAGE_DUTCH               = 6,
   RETRO_LANGUAGE_PORTUGUESE_BRAZIL   = 7,
   RETRO_LANGUAGE_PORTUGUESE_PORTUGAL = 8,
   RETRO_LANGUAGE_RUSSIAN             = 9,
   RETRO_LANGUAGE_KOREAN              = 10,
   RETRO_LANGUAGE_CHINESE_TRADITIONAL = 11,
   RETRO_LANGUAGE_CHINESE_SIMPLIFIED  = 12,
   RETRO_LANGUAGE_ESPERANTO           = 13,
   RETRO_LANGUAGE_POLISH              = 14,
   RETRO_LANGUAGE_VIETNAMESE          = 15,
   RETRO_LANGUAGE_ARABIC              = 16,
   RETRO_LANGUAGE_GREEK               = 17,
   RETRO_LANGUAGE_TURKISH             = 18,
   RETRO_LANGUAGE_SLOVAK              = 19,
   RETRO_LANGUAGE_PERSIAN             = 20,
   RETRO_LANGUAGE_HEBREW              = 21,
   RETRO_LANGUAGE_ASTURIAN            = 22,
   RETRO_LANGUAGE_FINNISH             = 23,
   RETRO_LANGUAGE_INDONESIAN          = 24,
   RETRO_LANGUAGE_SWEDISH             = 25,
   RETRO_LANGUAGE_UKRAINIAN           = 26,
   RETRO_LANGUAGE_CZECH               = 27,
   RETRO_LANGUAGE_CATALAN_VALENCIA    = 28,
   RETRO_LANGUAGE_CATALAN             = 29,
   RETRO_LANGUAGE_BRITISH_ENGLISH     = 30,
   RETRO_LANGUAGE_HUNGARIAN           = 31,
   RETRO_LANGUAGE_BELARUSIAN          = 32,
   RETRO_LANGUAGE_GALICIAN            = 33,
   RETRO_LANGUAGE_NORWEGIAN           = 34,
   RETRO_LANGUAGE_IRISH               = 35,
   RETRO_LANGUAGE_LAST,

   RETRO_LANGUAGE_DUMMY          = INT_MAX
};


#define RETRO_MEMORY_MASK        0xff

#define RETRO_MEMORY_SAVE_RAM    0

#define RETRO_MEMORY_RTC         1

#define RETRO_MEMORY_SYSTEM_RAM  2

#define RETRO_MEMORY_VIDEO_RAM   3

#define RETRO_MEMORY_ROM   4


enum retro_key
{
   RETROK_UNKNOWN        = 0,
   RETROK_FIRST          = 0,
   RETROK_BACKSPACE      = 8,
   RETROK_TAB            = 9,
   RETROK_CLEAR          = 12,
   RETROK_RETURN         = 13,
   RETROK_PAUSE          = 19,
   RETROK_ESCAPE         = 27,
   RETROK_SPACE          = 32,
   RETROK_EXCLAIM        = 33,
   RETROK_QUOTEDBL       = 34,
   RETROK_HASH           = 35,
   RETROK_DOLLAR         = 36,
   RETROK_AMPERSAND      = 38,
   RETROK_QUOTE          = 39,
   RETROK_LEFTPAREN      = 40,
   RETROK_RIGHTPAREN     = 41,
   RETROK_ASTERISK       = 42,
   RETROK_PLUS           = 43,
   RETROK_COMMA          = 44,
   RETROK_MINUS          = 45,
   RETROK_PERIOD         = 46,
   RETROK_SLASH          = 47,
   RETROK_0              = 48,
   RETROK_1              = 49,
   RETROK_2              = 50,
   RETROK_3              = 51,
   RETROK_4              = 52,
   RETROK_5              = 53,
   RETROK_6              = 54,
   RETROK_7              = 55,
   RETROK_8              = 56,
   RETROK_9              = 57,
   RETROK_COLON          = 58,
   RETROK_SEMICOLON      = 59,
   RETROK_LESS           = 60,
   RETROK_EQUALS         = 61,
   RETROK_GREATER        = 62,
   RETROK_QUESTION       = 63,
   RETROK_AT             = 64,
   RETROK_LEFTBRACKET    = 91,
   RETROK_BACKSLASH      = 92,
   RETROK_RIGHTBRACKET   = 93,
   RETROK_CARET          = 94,
   RETROK_UNDERSCORE     = 95,
   RETROK_BACKQUOTE      = 96,
   RETROK_a              = 97,
   RETROK_b              = 98,
   RETROK_c              = 99,
   RETROK_d              = 100,
   RETROK_e              = 101,
   RETROK_f              = 102,
   RETROK_g              = 103,
   RETROK_h              = 104,
   RETROK_i              = 105,
   RETROK_j              = 106,
   RETROK_k              = 107,
   RETROK_l              = 108,
   RETROK_m              = 109,
   RETROK_n              = 110,
   RETROK_o              = 111,
   RETROK_p              = 112,
   RETROK_q              = 113,
   RETROK_r              = 114,
   RETROK_s              = 115,
   RETROK_t              = 116,
   RETROK_u              = 117,
   RETROK_v              = 118,
   RETROK_w              = 119,
   RETROK_x              = 120,
   RETROK_y              = 121,
   RETROK_z              = 122,
   RETROK_LEFTBRACE      = 123,
   RETROK_BAR            = 124,
   RETROK_RIGHTBRACE     = 125,
   RETROK_TILDE          = 126,
   RETROK_DELETE         = 127,

   RETROK_KP0            = 256,
   RETROK_KP1            = 257,
   RETROK_KP2            = 258,
   RETROK_KP3            = 259,
   RETROK_KP4            = 260,
   RETROK_KP5            = 261,
   RETROK_KP6            = 262,
   RETROK_KP7            = 263,
   RETROK_KP8            = 264,
   RETROK_KP9            = 265,
   RETROK_KP_PERIOD      = 266,
   RETROK_KP_DIVIDE      = 267,
   RETROK_KP_MULTIPLY    = 268,
   RETROK_KP_MINUS       = 269,
   RETROK_KP_PLUS        = 270,
   RETROK_KP_ENTER       = 271,
   RETROK_KP_EQUALS      = 272,

   RETROK_UP             = 273,
   RETROK_DOWN           = 274,
   RETROK_RIGHT          = 275,
   RETROK_LEFT           = 276,
   RETROK_INSERT         = 277,
   RETROK_HOME           = 278,
   RETROK_END            = 279,
   RETROK_PAGEUP         = 280,
   RETROK_PAGEDOWN       = 281,

   RETROK_F1             = 282,
   RETROK_F2             = 283,
   RETROK_F3             = 284,
   RETROK_F4             = 285,
   RETROK_F5             = 286,
   RETROK_F6             = 287,
   RETROK_F7             = 288,
   RETROK_F8             = 289,
   RETROK_F9             = 290,
   RETROK_F10            = 291,
   RETROK_F11            = 292,
   RETROK_F12            = 293,
   RETROK_F13            = 294,
   RETROK_F14            = 295,
   RETROK_F15            = 296,

   RETROK_NUMLOCK        = 300,
   RETROK_CAPSLOCK       = 301,
   RETROK_SCROLLOCK      = 302,
   RETROK_RSHIFT         = 303,
   RETROK_LSHIFT         = 304,
   RETROK_RCTRL          = 305,
   RETROK_LCTRL          = 306,
   RETROK_RALT           = 307,
   RETROK_LALT           = 308,
   RETROK_RMETA          = 309,
   RETROK_LMETA          = 310,
   RETROK_LSUPER         = 311,
   RETROK_RSUPER         = 312,
   RETROK_MODE           = 313,
   RETROK_COMPOSE        = 314,

   RETROK_HELP           = 315,
   RETROK_PRINT          = 316,
   RETROK_SYSREQ         = 317,
   RETROK_BREAK          = 318,
   RETROK_MENU           = 319,
   RETROK_POWER          = 320,
   RETROK_EURO           = 321,
   RETROK_UNDO           = 322,
   RETROK_OEM_102        = 323,

   RETROK_BROWSER_BACK      = 324,
   RETROK_BROWSER_FORWARD   = 325,
   RETROK_BROWSER_REFRESH   = 326,
   RETROK_BROWSER_STOP      = 327,
   RETROK_BROWSER_SEARCH    = 328,
   RETROK_BROWSER_FAVORITES = 329,
   RETROK_BROWSER_HOME      = 330,
   RETROK_VOLUME_MUTE       = 331,
   RETROK_VOLUME_DOWN       = 332,
   RETROK_VOLUME_UP         = 333,
   RETROK_MEDIA_NEXT        = 334,
   RETROK_MEDIA_PREV        = 335,
   RETROK_MEDIA_STOP        = 336,
   RETROK_MEDIA_PLAY_PAUSE  = 337,
   RETROK_LAUNCH_MAIL       = 338,
   RETROK_LAUNCH_MEDIA      = 339,
   RETROK_LAUNCH_APP1       = 340,
   RETROK_LAUNCH_APP2       = 341,

   RETROK_LAST,

   RETROK_DUMMY          = INT_MAX /* Ensure sizeof(enum) == sizeof(int) */
};

enum retro_mod
{
   RETROKMOD_NONE       = 0x0000,

   RETROKMOD_SHIFT      = 0x01,
   RETROKMOD_CTRL       = 0x02,
   RETROKMOD_ALT        = 0x04,
   RETROKMOD_META       = 0x08,

   RETROKMOD_NUMLOCK    = 0x10,
   RETROKMOD_CAPSLOCK   = 0x20,
   RETROKMOD_SCROLLOCK  = 0x40,

   RETROKMOD_DUMMY = INT_MAX /* Ensure sizeof(enum) == sizeof(int) */
};


#define RETRO_ENVIRONMENT_EXPERIMENTAL 0x10000

#define RETRO_ENVIRONMENT_PRIVATE 0x20000

#define RETRO_ENVIRONMENT_SET_ROTATION  1

#define RETRO_ENVIRONMENT_GET_OVERSCAN  2

#define RETRO_ENVIRONMENT_GET_CAN_DUPE  3


#define RETRO_ENVIRONMENT_SET_MESSAGE   6

#define RETRO_ENVIRONMENT_SHUTDOWN      7

#define RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL 8

#define RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY 9

#define RETRO_ENVIRONMENT_SET_PIXEL_FORMAT 10

#define RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS 11

#define RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK 12

#define RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE 13

#define RETRO_ENVIRONMENT_SET_HW_RENDER 14

#define RETRO_ENVIRONMENT_GET_VARIABLE 15

#define RETRO_ENVIRONMENT_SET_VARIABLES 16

#define RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE 17

#define RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME 18

#define RETRO_ENVIRONMENT_GET_LIBRETRO_PATH 19


#define RETRO_ENVIRONMENT_SET_FRAME_TIME_CALLBACK 21

#define RETRO_ENVIRONMENT_SET_AUDIO_CALLBACK 22

#define RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE 23

#define RETRO_ENVIRONMENT_GET_INPUT_DEVICE_CAPABILITIES 24

#define RETRO_ENVIRONMENT_GET_SENSOR_INTERFACE (25 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_CAMERA_INTERFACE (26 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_LOG_INTERFACE 27

#define RETRO_ENVIRONMENT_GET_PERF_INTERFACE 28

#define RETRO_ENVIRONMENT_GET_LOCATION_INTERFACE 29

#define RETRO_ENVIRONMENT_GET_CONTENT_DIRECTORY 30

#define RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY 30

#define RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY 31

#define RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO 32

#define RETRO_ENVIRONMENT_SET_PROC_ADDRESS_CALLBACK 33

#define RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO 34

#define RETRO_ENVIRONMENT_SET_CONTROLLER_INFO 35

#define RETRO_ENVIRONMENT_SET_MEMORY_MAPS (36 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_SET_GEOMETRY 37

#define RETRO_ENVIRONMENT_GET_USERNAME 38

#define RETRO_ENVIRONMENT_GET_LANGUAGE 39

#define RETRO_ENVIRONMENT_GET_CURRENT_SOFTWARE_FRAMEBUFFER (40 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_HW_RENDER_INTERFACE (41 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS (42 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_SET_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE (43 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS 44

#define RETRO_ENVIRONMENT_SET_HW_SHARED_CONTEXT (44 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_VFS_INTERFACE (45 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_LED_INTERFACE (46 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE (47 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_MIDI_INTERFACE (48 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_FASTFORWARDING (49 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_TARGET_REFRESH_RATE (50 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_INPUT_BITMASKS (51 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION 52

/**
 * @copybrief RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2
 *
 * @deprecated This environment call has been superseded
 * by RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2,
 * which supports categorizing options into groups.
 * This environment call should only be used to maintain compatibility
 * with older cores and frontends.
 *
 * This environment call is intended to replace \c RETRO_ENVIRONMENT_SET_VARIABLES,
 * and should only be called if \c RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION
 * returns an API version of at least 1.
 *
 * This should be called the first time as early as possible,
 * ideally in \c retro_set_environment (but \c retro_load_game is acceptable).
 * It may then be called again later to update
 * the core's options and their associated values,
 * as long as the number of options doesn't change
 * from the number given in the first call.
 *
 * The core can retrieve option values at any time with \c RETRO_ENVIRONMENT_GET_VARIABLE.
 * If a saved value for a core option doesn't match the option definition's values,
 * the frontend may treat it as incorrect and revert to the default.
 *
 * Core options and their values are usually defined in a large static array,
 * but they may be generated at runtime based on the loaded game or system state.
 * Here are some use cases for that:
 *
 * @li Selecting a particular file from one of the
 *     \ref RETRO_ENVIRONMENT_GET_ASSET_DIRECTORY "frontend's"
 *     \ref RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY "content"
 *     \ref RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY "directories",
 *     such as a memory card image or figurine data file.
 * @li Excluding options that are not relevant to the current game,
 *     for cores that define a large number of possible options.
 * @li Choosing a default value at runtime for a specific game,
 *     such as a BIOS file whose region matches that of the loaded content.
 *
 * @note A guiding principle of libretro's API design is that
 * all common interactions (gameplay, menu navigation, etc.)
 * should be possible without a keyboard.
 * This implies that cores should keep the number of options and values
 * as low as possible.
 *
 * Example entry:
 * @code
 * {
 *     "foo_option",
 *     "Speed hack coprocessor X",
 *     "Provides increased performance at the expense of reduced accuracy",
 *     {
 *         { "false",    NULL },
 *         { "true",     NULL },
 *         { "unstable", "Turbo (Unstable)" },
 *         { NULL, NULL },
 *     },
 *     "false"
 * }
 * @endcode
 *
 * @param[in] data <tt>const struct retro_core_option_definition *</tt>.
 * Pointer to one or more core option definitions,
 * terminated by a \ref retro_core_option_definition whose values are all zero.
 * May be \c NULL, in which case the frontend will remove all existing core options.
 * The frontend must maintain its own copy of this object,
 * including all strings and subobjects.
 * @return \c true if this environment call is available.
 *
 * @see retro_core_option_definition
 * @see RETRO_ENVIRONMENT_GET_VARIABLE
 * @see RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL
 */
#define RETRO_ENVIRONMENT_SET_CORE_OPTIONS 53

#define RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL 54

#define RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY 55

#define RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER 56

#define RETRO_ENVIRONMENT_GET_DISK_CONTROL_INTERFACE_VERSION 57

#define RETRO_ENVIRONMENT_SET_DISK_CONTROL_EXT_INTERFACE 58

#define RETRO_ENVIRONMENT_GET_MESSAGE_INTERFACE_VERSION 59

#define RETRO_ENVIRONMENT_SET_MESSAGE_EXT 60

#define RETRO_ENVIRONMENT_GET_INPUT_MAX_USERS 61

#define RETRO_ENVIRONMENT_SET_AUDIO_BUFFER_STATUS_CALLBACK 62

#define RETRO_ENVIRONMENT_SET_MINIMUM_AUDIO_LATENCY 63

#define RETRO_ENVIRONMENT_SET_FASTFORWARDING_OVERRIDE 64

#define RETRO_ENVIRONMENT_SET_CONTENT_INFO_OVERRIDE 65

#define RETRO_ENVIRONMENT_GET_GAME_INFO_EXT 66

/**
 * Defines a set of core options that can be shown and configured by the frontend,
 * so that the player may customize their gameplay experience to their liking.
 *
 * @note This environment call is intended to replace
 * \c RETRO_ENVIRONMENT_SET_VARIABLES and \c RETRO_ENVIRONMENT_SET_CORE_OPTIONS,
 * and should only be called if \c RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION
 * returns an API version of at least 2.
 *
 * This should be called the first time as early as possible,
 * ideally in \c retro_set_environment (but \c retro_load_game is acceptable).
 * It may then be called again later to update
 * the core's options and their associated values,
 * as long as the number of options doesn't change
 * from the number given in the first call.
 *
 * The core can retrieve option values at any time with \c RETRO_ENVIRONMENT_GET_VARIABLE.
 * If a saved value for a core option doesn't match the option definition's values,
 * the frontend may treat it as incorrect and revert to the default.
 *
 * Core options and their values are usually defined in a large static array,
 * but they may be generated at runtime based on the loaded game or system state.
 * Here are some use cases for that:
 *
 * @li Selecting a particular file from one of the
 *     \ref RETRO_ENVIRONMENT_GET_ASSET_DIRECTORY "frontend's"
 *     \ref RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY "content"
 *     \ref RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY "directories",
 *     such as a memory card image or figurine data file.
 * @li Excluding options that are not relevant to the current game,
 *     for cores that define a large number of possible options.
 * @li Choosing a default value at runtime for a specific game,
 *     such as a BIOS file whose region matches that of the loaded content.
 *
 * @note A guiding principle of libretro's API design is that
 * all common interactions (gameplay, menu navigation, etc.)
 * should be possible without a keyboard.
 * This implies that cores should keep the number of options and values
 * as low as possible.
 *
 * @param[in] data <tt>const struct retro_core_options_v2 *</tt>.
 * Pointer to a core's options and their associated categories.
 * May be \c NULL, in which case the frontend will remove all existing core options.
 * The frontend must maintain its own copy of this object,
 * including all strings and subobjects.
 * @return \c true if this environment call is available
 * and the frontend supports categories.
 * Note that this environment call is guaranteed to successfully register
 * the provided core options,
 * so the return value does not indicate success or failure.
 *
 * @see retro_core_options_v2
 * @see retro_core_option_v2_category
 * @see retro_core_option_v2_definition
 * @see RETRO_ENVIRONMENT_GET_VARIABLE
 * @see RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL
 */
#define RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2 67

#define RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2_INTL 68

#define RETRO_ENVIRONMENT_SET_CORE_OPTIONS_UPDATE_DISPLAY_CALLBACK 69

#define RETRO_ENVIRONMENT_SET_VARIABLE 70

#define RETRO_ENVIRONMENT_GET_THROTTLE_STATE (71 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_SAVESTATE_CONTEXT (72 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_SUPPORT (73 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_JIT_CAPABLE 74

#define RETRO_ENVIRONMENT_GET_MICROPHONE_INTERFACE (75 | RETRO_ENVIRONMENT_EXPERIMENTAL)


#define RETRO_ENVIRONMENT_GET_DEVICE_POWER (77 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_SET_NETPACKET_INTERFACE 78

#define RETRO_ENVIRONMENT_GET_DEVICE_POWER (77 | RETRO_ENVIRONMENT_EXPERIMENTAL)

/**
 * Returns the "playlist" directory of the frontend.
 *
 * This directory can be used to store core generated playlists, in case
 * this internal functionality is available (e.g. internal core game detection
 * engine).
 *
 * @param[out] data <tt>const char **</tt>.
 * May be \c NULL. If so, no such directory is defined, and it's up to the
 * implementation to find a suitable directory.
 * @return \c true if the environment call is available.
 */
#define RETRO_ENVIRONMENT_GET_PLAYLIST_DIRECTORY 79

#define RETRO_ENVIRONMENT_GET_FILE_BROWSER_START_DIRECTORY 80

#define RETRO_ENVIRONMENT_GET_TARGET_SAMPLE_RATE (81 | RETRO_ENVIRONMENT_EXPERIMENTAL)

#define RETRO_ENVIRONMENT_GET_NETPLAY_CLIENT_INDEX (82 | RETRO_ENVIRONMENT_EXPERIMENTAL)



struct retro_vfs_file_handle;

struct retro_vfs_dir_handle;


#define RETRO_VFS_FILE_ACCESS_READ            (1 << 0)

#define RETRO_VFS_FILE_ACCESS_WRITE           (1 << 1)

#define RETRO_VFS_FILE_ACCESS_READ_WRITE      (RETRO_VFS_FILE_ACCESS_READ | RETRO_VFS_FILE_ACCESS_WRITE)

#define RETRO_VFS_FILE_ACCESS_UPDATE_EXISTING (1 << 2) /* Prevents discarding content of existing files opened for writing */



#define RETRO_VFS_FILE_ACCESS_HINT_NONE              (0)

#define RETRO_VFS_FILE_ACCESS_HINT_FREQUENT_ACCESS   (1 << 0)



#define RETRO_VFS_SEEK_POSITION_START    0

#define RETRO_VFS_SEEK_POSITION_CURRENT  1

#define RETRO_VFS_SEEK_POSITION_END      2



#define RETRO_VFS_STAT_IS_VALID               (1 << 0)

#define RETRO_VFS_STAT_IS_DIRECTORY           (1 << 1)

#define RETRO_VFS_STAT_IS_CHARACTER_SPECIAL   (1 << 2)


typedef const char *(RETRO_CALLCONV *retro_vfs_get_path_t)(struct retro_vfs_file_handle *stream);

typedef struct retro_vfs_file_handle *(RETRO_CALLCONV *retro_vfs_open_t)(const char *path, unsigned mode, unsigned hints);

typedef int (RETRO_CALLCONV *retro_vfs_close_t)(struct retro_vfs_file_handle *stream);

typedef int64_t (RETRO_CALLCONV *retro_vfs_size_t)(struct retro_vfs_file_handle *stream);

typedef int64_t (RETRO_CALLCONV *retro_vfs_truncate_t)(struct retro_vfs_file_handle *stream, int64_t length);

typedef int64_t (RETRO_CALLCONV *retro_vfs_tell_t)(struct retro_vfs_file_handle *stream);

typedef int64_t (RETRO_CALLCONV *retro_vfs_seek_t)(struct retro_vfs_file_handle *stream, int64_t offset, int seek_position);

typedef int64_t (RETRO_CALLCONV *retro_vfs_read_t)(struct retro_vfs_file_handle *stream, void *s, uint64_t len);

typedef int64_t (RETRO_CALLCONV *retro_vfs_write_t)(struct retro_vfs_file_handle *stream, const void *s, uint64_t len);

typedef int (RETRO_CALLCONV *retro_vfs_flush_t)(struct retro_vfs_file_handle *stream);

typedef int (RETRO_CALLCONV *retro_vfs_remove_t)(const char *path);

typedef int (RETRO_CALLCONV *retro_vfs_rename_t)(const char *old_path, const char *new_path);

typedef int (RETRO_CALLCONV *retro_vfs_stat_t)(const char *path, int32_t *size);

typedef int (RETRO_CALLCONV *retro_vfs_mkdir_t)(const char *dir);

typedef struct retro_vfs_dir_handle *(RETRO_CALLCONV *retro_vfs_opendir_t)(const char *dir, bool include_hidden);

typedef bool (RETRO_CALLCONV *retro_vfs_readdir_t)(struct retro_vfs_dir_handle *dirstream);

typedef const char *(RETRO_CALLCONV *retro_vfs_dirent_get_name_t)(struct retro_vfs_dir_handle *dirstream);

typedef bool (RETRO_CALLCONV *retro_vfs_dirent_is_dir_t)(struct retro_vfs_dir_handle *dirstream);

typedef int (RETRO_CALLCONV *retro_vfs_closedir_t)(struct retro_vfs_dir_handle *dirstream);

struct retro_vfs_interface
{
	retro_vfs_get_path_t get_path;

	retro_vfs_open_t open;

	retro_vfs_close_t close;

	retro_vfs_size_t size;

	retro_vfs_tell_t tell;

	retro_vfs_seek_t seek;

	retro_vfs_read_t read;

	retro_vfs_write_t write;

	retro_vfs_flush_t flush;

	retro_vfs_remove_t remove;

	retro_vfs_rename_t rename;

   retro_vfs_truncate_t truncate;

   retro_vfs_stat_t stat;

   retro_vfs_mkdir_t mkdir;

   retro_vfs_opendir_t opendir;

   retro_vfs_readdir_t readdir;

   retro_vfs_dirent_get_name_t dirent_get_name;

   retro_vfs_dirent_is_dir_t dirent_is_dir;

   retro_vfs_closedir_t closedir;
};

struct retro_vfs_interface_info
{
   uint32_t required_interface_version;

   struct retro_vfs_interface *iface;
};



enum retro_hw_render_interface_type
{
   RETRO_HW_RENDER_INTERFACE_VULKAN     = 0,

   RETRO_HW_RENDER_INTERFACE_D3D9       = 1,

   RETRO_HW_RENDER_INTERFACE_D3D10      = 2,

   RETRO_HW_RENDER_INTERFACE_D3D11      = 3,

   RETRO_HW_RENDER_INTERFACE_D3D12      = 4,

   RETRO_HW_RENDER_INTERFACE_GSKIT_PS2  = 5,

   RETRO_HW_RENDER_INTERFACE_DEKO3D     = 6,

   RETRO_HW_RENDER_INTERFACE_DUMMY      = INT_MAX
};

struct retro_hw_render_interface
{
   enum retro_hw_render_interface_type interface_type;

   unsigned interface_version;
};



typedef void (RETRO_CALLCONV *retro_set_led_state_t)(int led, int state);

struct retro_led_interface
{
   retro_set_led_state_t set_led_state;
};



enum retro_av_enable_flags
{
   RETRO_AV_ENABLE_VIDEO = (1 << 0),

   RETRO_AV_ENABLE_AUDIO = (1 << 1),

   RETRO_AV_ENABLE_FAST_SAVESTATES = (1 << 2),

   RETRO_AV_ENABLE_HARD_DISABLE_AUDIO = (1 << 3),

   RETRO_AV_ENABLE_DUMMY = INT_MAX
};



typedef bool (RETRO_CALLCONV *retro_midi_input_enabled_t)(void);

typedef bool (RETRO_CALLCONV *retro_midi_output_enabled_t)(void);

typedef bool (RETRO_CALLCONV *retro_midi_read_t)(uint8_t *byte);

typedef bool (RETRO_CALLCONV *retro_midi_write_t)(uint8_t byte, uint32_t delta_time);

typedef bool (RETRO_CALLCONV *retro_midi_flush_t)(void);

struct retro_midi_interface
{
   retro_midi_input_enabled_t input_enabled;

   retro_midi_output_enabled_t output_enabled;

   retro_midi_read_t read;

   retro_midi_write_t write;

   retro_midi_flush_t flush;
};



enum retro_hw_render_context_negotiation_interface_type
{
   RETRO_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_VULKAN = 0,

   RETRO_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_DUMMY = INT_MAX
};

struct retro_hw_render_context_negotiation_interface
{
   enum retro_hw_render_context_negotiation_interface_type interface_type;

   unsigned interface_version;
};



#define RETRO_SERIALIZATION_QUIRK_INCOMPLETE (1 << 0)

#define RETRO_SERIALIZATION_QUIRK_MUST_INITIALIZE (1 << 1)

#define RETRO_SERIALIZATION_QUIRK_CORE_VARIABLE_SIZE (1 << 2)

#define RETRO_SERIALIZATION_QUIRK_FRONT_VARIABLE_SIZE (1 << 3)

#define RETRO_SERIALIZATION_QUIRK_SINGLE_SESSION (1 << 4)

#define RETRO_SERIALIZATION_QUIRK_ENDIAN_DEPENDENT (1 << 5)

#define RETRO_SERIALIZATION_QUIRK_PLATFORM_DEPENDENT (1 << 6)




#define RETRO_MEMDESC_CONST      (1 << 0)

#define RETRO_MEMDESC_BIGENDIAN  (1 << 1)

#define RETRO_MEMDESC_SYSTEM_RAM (1 << 2)

#define RETRO_MEMDESC_SAVE_RAM   (1 << 3)

#define RETRO_MEMDESC_VIDEO_RAM  (1 << 4)

#define RETRO_MEMDESC_ALIGN_2    (1 << 16)

#define RETRO_MEMDESC_ALIGN_4    (2 << 16)

#define RETRO_MEMDESC_ALIGN_8    (3 << 16)

#define RETRO_MEMDESC_MINSIZE_2  (1 << 24)

#define RETRO_MEMDESC_MINSIZE_4  (2 << 24)

#define RETRO_MEMDESC_MINSIZE_8  (3 << 24)


struct retro_memory_descriptor
{
   uint64_t flags;

   void *ptr;

   size_t offset;

   size_t start;

   size_t select;

   size_t disconnect;

   size_t len;

   const char *addrspace;






};

struct retro_memory_map
{
   const struct retro_memory_descriptor *descriptors;

   unsigned num_descriptors;
};



struct retro_controller_description
{
   const char *desc;

   unsigned id;
};

struct retro_controller_info
{

   const struct retro_controller_description *types;

   unsigned num_types;
};



struct retro_subsystem_memory_info
{
   const char *extension;

   unsigned type;
};

struct retro_subsystem_rom_info
{
   const char *desc;

   const char *valid_extensions;

   bool need_fullpath;

   bool block_extract;

   bool required;

   const struct retro_subsystem_memory_info *memory;

   unsigned num_memory;
};

struct retro_subsystem_info
{
   const char *desc;

   const char *ident;

   const struct retro_subsystem_rom_info *roms;

   unsigned num_roms;

   unsigned id;
};



typedef void (RETRO_CALLCONV *retro_proc_address_t)(void);

typedef retro_proc_address_t (RETRO_CALLCONV *retro_get_proc_address_t)(const char *sym);

struct retro_get_proc_address_interface
{
   retro_get_proc_address_t get_proc_address;
};



enum retro_log_level
{
   RETRO_LOG_DEBUG = 0,

   RETRO_LOG_INFO,

   RETRO_LOG_WARN,

   RETRO_LOG_ERROR,

   RETRO_LOG_DUMMY = INT_MAX
};

typedef void (RETRO_CALLCONV *retro_log_printf_t)(enum retro_log_level level,
      const char *fmt, ...);

struct retro_log_callback
{
   retro_log_printf_t log;
};




#define RETRO_SIMD_SSE      (1 << 0)

#define RETRO_SIMD_SSE2     (1 << 1)

#define RETRO_SIMD_VMX      (1 << 2)

#define RETRO_SIMD_VMX128   (1 << 3)

#define RETRO_SIMD_AVX      (1 << 4)

#define RETRO_SIMD_NEON     (1 << 5)

#define RETRO_SIMD_SSE3     (1 << 6)

#define RETRO_SIMD_SSSE3    (1 << 7)

#define RETRO_SIMD_MMX      (1 << 8)

#define RETRO_SIMD_MMXEXT   (1 << 9)

#define RETRO_SIMD_SSE4     (1 << 10)

#define RETRO_SIMD_SSE42    (1 << 11)

#define RETRO_SIMD_AVX2     (1 << 12)

#define RETRO_SIMD_VFPU     (1 << 13)

#define RETRO_SIMD_PS       (1 << 14)

#define RETRO_SIMD_AES      (1 << 15)

#define RETRO_SIMD_VFPV3    (1 << 16)

#define RETRO_SIMD_VFPV4    (1 << 17)

#define RETRO_SIMD_POPCNT   (1 << 18)

#define RETRO_SIMD_MOVBE    (1 << 19)

#define RETRO_SIMD_CMOV     (1 << 20)

#define RETRO_SIMD_ASIMD    (1 << 21)


typedef uint64_t retro_perf_tick_t;

typedef int64_t retro_time_t;

struct retro_perf_counter
{
   const char *ident;

   retro_perf_tick_t start;

   retro_perf_tick_t total;

   retro_perf_tick_t call_cnt;

   bool registered;
};

typedef retro_time_t (RETRO_CALLCONV *retro_perf_get_time_usec_t)(void);

typedef retro_perf_tick_t (RETRO_CALLCONV *retro_perf_get_counter_t)(void);

typedef uint64_t (RETRO_CALLCONV *retro_get_cpu_features_t)(void);

typedef void (RETRO_CALLCONV *retro_perf_log_t)(void);

typedef void (RETRO_CALLCONV *retro_perf_register_t)(struct retro_perf_counter *counter);

typedef void (RETRO_CALLCONV *retro_perf_start_t)(struct retro_perf_counter *counter);

typedef void (RETRO_CALLCONV *retro_perf_stop_t)(struct retro_perf_counter *counter);

struct retro_perf_callback
{
   retro_perf_get_time_usec_t    get_time_usec;

   retro_get_cpu_features_t      get_cpu_features;

   retro_perf_get_counter_t      get_perf_counter;

   retro_perf_register_t         perf_register;

   retro_perf_start_t            perf_start;

   retro_perf_stop_t             perf_stop;

   retro_perf_log_t              perf_log;
};



enum retro_sensor_action
{
   RETRO_SENSOR_ACCELEROMETER_ENABLE = 0,

   RETRO_SENSOR_ACCELEROMETER_DISABLE,

   RETRO_SENSOR_GYROSCOPE_ENABLE,

   RETRO_SENSOR_GYROSCOPE_DISABLE,

   RETRO_SENSOR_ILLUMINANCE_ENABLE,

   RETRO_SENSOR_ILLUMINANCE_DISABLE,

   RETRO_SENSOR_DUMMY = INT_MAX
};


#define RETRO_SENSOR_ACCELEROMETER_X 0

#define RETRO_SENSOR_ACCELEROMETER_Y 1

#define RETRO_SENSOR_ACCELEROMETER_Z 2

#define RETRO_SENSOR_GYROSCOPE_X 3

#define RETRO_SENSOR_GYROSCOPE_Y 4

#define RETRO_SENSOR_GYROSCOPE_Z 5

#define RETRO_SENSOR_ILLUMINANCE 6

typedef bool (RETRO_CALLCONV *retro_set_sensor_state_t)(unsigned port,
      enum retro_sensor_action action, unsigned rate);

typedef float (RETRO_CALLCONV *retro_sensor_get_input_t)(unsigned port, unsigned id);

struct retro_sensor_interface
{
   retro_set_sensor_state_t set_sensor_state;

   retro_sensor_get_input_t get_sensor_input;
};



enum retro_camera_buffer
{
   RETRO_CAMERA_BUFFER_OPENGL_TEXTURE = 0,

   RETRO_CAMERA_BUFFER_RAW_FRAMEBUFFER,

   RETRO_CAMERA_BUFFER_DUMMY = INT_MAX
};

typedef bool (RETRO_CALLCONV *retro_camera_start_t)(void);

typedef void (RETRO_CALLCONV *retro_camera_stop_t)(void);

typedef void (RETRO_CALLCONV *retro_camera_lifetime_status_t)(void);

typedef void (RETRO_CALLCONV *retro_camera_frame_raw_framebuffer_t)(const uint32_t *buffer,
      unsigned width, unsigned height, size_t pitch);

typedef void (RETRO_CALLCONV *retro_camera_frame_opengl_texture_t)(unsigned texture_id,
      unsigned texture_target, const float *affine);

struct retro_camera_callback
{
   uint64_t caps;

   unsigned width;

   unsigned height;

   retro_camera_start_t start;

   retro_camera_stop_t stop;

   retro_camera_frame_raw_framebuffer_t frame_raw_framebuffer;

   retro_camera_frame_opengl_texture_t frame_opengl_texture;

   retro_camera_lifetime_status_t initialized;

   retro_camera_lifetime_status_t deinitialized;
};



typedef void (RETRO_CALLCONV *retro_location_set_interval_t)(unsigned interval_ms,
      unsigned interval_distance);

typedef bool (RETRO_CALLCONV *retro_location_start_t)(void);

typedef void (RETRO_CALLCONV *retro_location_stop_t)(void);

typedef bool (RETRO_CALLCONV *retro_location_get_position_t)(double *lat, double *lon,
      double *horiz_accuracy, double *vert_accuracy);

typedef void (RETRO_CALLCONV *retro_location_lifetime_status_t)(void);

struct retro_location_callback
{
   retro_location_start_t         start;

   retro_location_stop_t          stop;

   retro_location_get_position_t  get_position;

   retro_location_set_interval_t  set_interval;

   retro_location_lifetime_status_t initialized;

   retro_location_lifetime_status_t deinitialized;
};



enum retro_rumble_effect
{
   RETRO_RUMBLE_STRONG = 0,
   RETRO_RUMBLE_WEAK = 1,

   RETRO_RUMBLE_DUMMY = INT_MAX
};

typedef bool (RETRO_CALLCONV *retro_set_rumble_state_t)(unsigned port,
      enum retro_rumble_effect effect, uint16_t strength);

struct retro_rumble_interface
{
   retro_set_rumble_state_t set_rumble_state;
};


typedef void (RETRO_CALLCONV *retro_audio_callback_t)(void);

typedef void (RETRO_CALLCONV *retro_audio_set_state_callback_t)(bool enabled);

struct retro_audio_callback
{
   retro_audio_callback_t callback;

   retro_audio_set_state_callback_t set_state;
};

typedef int64_t retro_usec_t;

typedef void (RETRO_CALLCONV *retro_frame_time_callback_t)(retro_usec_t usec);

struct retro_frame_time_callback
{
   retro_frame_time_callback_t callback;

   retro_usec_t reference;
};


typedef void (RETRO_CALLCONV *retro_audio_buffer_status_callback_t)(
      bool active, unsigned occupancy, bool underrun_likely);

struct retro_audio_buffer_status_callback
{
   retro_audio_buffer_status_callback_t callback;
};


#define RETRO_HW_FRAME_BUFFER_VALID ((void*)-1)

typedef void (RETRO_CALLCONV *retro_hw_context_reset_t)(void);

typedef uintptr_t (RETRO_CALLCONV *retro_hw_get_current_framebuffer_t)(void);

typedef retro_proc_address_t (RETRO_CALLCONV *retro_hw_get_proc_address_t)(const char *sym);

enum retro_hw_context_type
{
   RETRO_HW_CONTEXT_NONE             = 0,
   RETRO_HW_CONTEXT_OPENGL           = 1,
   RETRO_HW_CONTEXT_OPENGLES2        = 2,
   RETRO_HW_CONTEXT_OPENGL_CORE      = 3,
   RETRO_HW_CONTEXT_OPENGLES3        = 4,
   RETRO_HW_CONTEXT_OPENGLES_VERSION = 5,

   RETRO_HW_CONTEXT_VULKAN           = 6,

   RETRO_HW_CONTEXT_D3D11            = 7,

   RETRO_HW_CONTEXT_D3D10            = 8,

   RETRO_HW_CONTEXT_D3D12            = 9,

   RETRO_HW_CONTEXT_D3D9             = 10,

   RETRO_HW_CONTEXT_DEKO3D           = 11,

   RETRO_HW_CONTEXT_DUMMY = INT_MAX
};

struct retro_hw_render_callback
{
   enum retro_hw_context_type context_type;

   retro_hw_context_reset_t context_reset;

   retro_hw_get_current_framebuffer_t get_current_framebuffer;

   retro_hw_get_proc_address_t get_proc_address;

   bool depth;

   bool stencil;


   bool bottom_left_origin;

   unsigned version_major;

   unsigned version_minor;

   bool cache_context;


   retro_hw_context_reset_t context_destroy;


   bool debug_context;
};

/* Callback type passed in RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK.
 * Called by the frontend in response to keyboard events.
 * down is set if the key is being pressed, or false if it is being released.
 * keycode is the RETROK value of the char.
 * character is the text character of the pressed key. (UTF-32).
 * key_modifiers is a set of RETROKMOD values or'ed together.
 *
 * The pressed/keycode state can be independent of the character.
 * It is also possible that multiple characters are generated from a
 * single keypress.
 * Keycode events should be treated separately from character events.
 * However, when possible, the frontend should try to synchronize these.
 * If only a character is posted, keycode should be RETROK_UNKNOWN.
 *
 * Similarly if only a keycode event is generated with no corresponding
 * character, character should be 0.
 */
typedef void (RETRO_CALLCONV *retro_keyboard_event_t)(bool down, unsigned keycode,
      uint32_t character, uint16_t key_modifiers);

struct retro_keyboard_callback
{
   retro_keyboard_event_t callback;
};


typedef bool (RETRO_CALLCONV *retro_set_eject_state_t)(bool ejected);

typedef bool (RETRO_CALLCONV *retro_get_eject_state_t)(void);

typedef unsigned (RETRO_CALLCONV *retro_get_image_index_t)(void);

typedef bool (RETRO_CALLCONV *retro_set_image_index_t)(unsigned index);

typedef unsigned (RETRO_CALLCONV *retro_get_num_images_t)(void);

struct retro_game_info;

typedef bool (RETRO_CALLCONV *retro_replace_image_index_t)(unsigned index,
      const struct retro_game_info *info);

typedef bool (RETRO_CALLCONV *retro_add_image_index_t)(void);

typedef bool (RETRO_CALLCONV *retro_set_initial_image_t)(unsigned index, const char *path);

typedef bool (RETRO_CALLCONV *retro_get_image_path_t)(unsigned index, char *s, size_t len);

typedef bool (RETRO_CALLCONV *retro_get_image_label_t)(unsigned index, char *s, size_t len);

struct retro_disk_control_callback
{
   retro_set_eject_state_t set_eject_state;

   retro_get_eject_state_t get_eject_state;

   retro_get_image_index_t get_image_index;

   retro_set_image_index_t set_image_index;

   retro_get_num_images_t  get_num_images;

   retro_replace_image_index_t replace_image_index;

   retro_add_image_index_t add_image_index;
};

struct retro_disk_control_ext_callback
{
   retro_set_eject_state_t set_eject_state;

   retro_get_eject_state_t get_eject_state;

   retro_get_image_index_t get_image_index;

   retro_set_image_index_t set_image_index;

   retro_get_num_images_t  get_num_images;

   retro_replace_image_index_t replace_image_index;

   retro_add_image_index_t add_image_index;

   retro_set_initial_image_t set_initial_image;

   retro_get_image_path_t get_image_path;

   retro_get_image_label_t get_image_label;
};



#define RETRO_NETPACKET_UNRELIABLE  0        /* Packet to be sent unreliable, depending on network quality it might not arrive. */
#define RETRO_NETPACKET_RELIABLE    (1 << 0) /* Reliable packets are guaranteed to arrive at the target in the order they were sent. */
#define RETRO_NETPACKET_UNSEQUENCED (1 << 1) /* Packet will not be sequenced with other packets and may arrive out of order. Cannot be set on reliable packets. */
#define RETRO_NETPACKET_FLUSH_HINT  (1 << 2) /* Request the packet and any previously buffered ones to be sent immediately */

#define RETRO_NETPACKET_BROADCAST 0xFFFF

typedef void (RETRO_CALLCONV *retro_netpacket_send_t)(int flags, const void* buf, size_t len, uint16_t client_id);

typedef void (RETRO_CALLCONV *retro_netpacket_poll_receive_t)(void);

typedef void (RETRO_CALLCONV *retro_netpacket_start_t)(uint16_t client_id, retro_netpacket_send_t send_fn, retro_netpacket_poll_receive_t poll_receive_fn);

typedef void (RETRO_CALLCONV *retro_netpacket_receive_t)(const void* buf, size_t len, uint16_t client_id);

typedef void (RETRO_CALLCONV *retro_netpacket_stop_t)(void);

typedef void (RETRO_CALLCONV *retro_netpacket_poll_t)(void);

typedef bool (RETRO_CALLCONV *retro_netpacket_connected_t)(uint16_t client_id);

typedef void (RETRO_CALLCONV *retro_netpacket_disconnected_t)(uint16_t client_id);

struct retro_netpacket_callback
{
   retro_netpacket_start_t        start;
   retro_netpacket_receive_t      receive;
   retro_netpacket_stop_t         stop;         /* Optional - may be NULL */
   retro_netpacket_poll_t         poll;         /* Optional - may be NULL */
   retro_netpacket_connected_t    connected;    /* Optional - may be NULL */
   retro_netpacket_disconnected_t disconnected; /* Optional - may be NULL */
   const char* protocol_version; /* Optional - if not NULL will be used instead of core version to decide if communication is compatible */
};

enum retro_pixel_format
{
   RETRO_PIXEL_FORMAT_0RGB1555 = 0,

   RETRO_PIXEL_FORMAT_XRGB8888 = 1,

   RETRO_PIXEL_FORMAT_RGB565   = 2,

   RETRO_PIXEL_FORMAT_UNKNOWN  = INT_MAX
};


enum retro_savestate_context
{
   RETRO_SAVESTATE_CONTEXT_NORMAL                 = 0,

   RETRO_SAVESTATE_CONTEXT_RUNAHEAD_SAME_INSTANCE = 1,

   RETRO_SAVESTATE_CONTEXT_RUNAHEAD_SAME_BINARY   = 2,

   RETRO_SAVESTATE_CONTEXT_ROLLBACK_NETPLAY       = 3,

   RETRO_SAVESTATE_CONTEXT_UNKNOWN                = INT_MAX
};



struct retro_message
{
   const char *msg;

   unsigned    frames;
};

enum retro_message_target
{
   RETRO_MESSAGE_TARGET_ALL = 0,

   RETRO_MESSAGE_TARGET_OSD,

   RETRO_MESSAGE_TARGET_LOG
};

enum retro_message_type
{
   /**
    * A standard on-screen message.
    *
    * Suitable for a variety of use cases,
    * such as messages about errors
    * or other important events.
    *
    * Frontends that display their own messages
    * should display this type of core-generated message the same way.
    */
   RETRO_MESSAGE_TYPE_NOTIFICATION = 0,

   RETRO_MESSAGE_TYPE_NOTIFICATION_ALT,

   RETRO_MESSAGE_TYPE_STATUS,

   RETRO_MESSAGE_TYPE_PROGRESS
};

struct retro_message_ext
{
   const char *msg;

   unsigned duration;

   /**
    * The relative importance of this message
    * when targeting \c RETRO_MESSAGE_TARGET_OSD.
    * Higher values indicate higher priority.
    *
    * The frontend should use this to prioritize messages
    * when it can't show all active messages at once,
    * or to remove messages from its queue if it's full.
    *
    * The relative display order of messages with the same priority
    * is left to the frontend's discretion,
    * although we suggest breaking ties
    * in favor of the most recently-submitted message.
    *
    * Frontends may handle deprioritized messages at their discretion;
    * such messages may have their \c duration altered,
    * be hidden without being delayed,
    * or even be discarded entirely.
    *
    * @note In the reference frontend (RetroArch),
    * the same priority values are used for frontend-generated notifications,
    * which are typically between 0 and 3 depending upon importance.
    *
    * Ignored for \c RETRO_MESSAGE_TARGET_LOG.
    */
   unsigned priority;

   enum retro_log_level level;

   enum retro_message_target target;

   enum retro_message_type type;

   /**
    * The progress of an asynchronous task.
    *
    * A value between 0 and 100 (inclusive) indicates the task's percentage,
    * and a value of -1 indicates a task of unknown completion.
    *
    * @note Since message type is a hint, a frontend may ignore progress values.
    * Where relevant, a core should include progress percentage within the message string,
    * such that the message intent remains clear when displayed
    * as a standard frontend-generated notification.
    *
    * Ignored for \c RETRO_MESSAGE_TARGET_LOG and for
    * message types other than \c RETRO_MESSAGE_TYPE_PROGRESS.
    */
   int8_t progress;
};


struct retro_input_descriptor
{
   unsigned port;
   unsigned device;
   unsigned index;
   unsigned id;

   const char *description;
};

struct retro_system_info
{
   const char *library_name;

   const char *library_version;

   const char *valid_extensions;

   bool        need_fullpath;

   bool        block_extract;
};

struct retro_system_content_info_override
{
   const char *extensions;

   bool need_fullpath;

   bool persistent_data;
};

struct retro_game_info_ext
{
   const char *full_path;

   const char *archive_path;

   const char *archive_file;

   const char *dir;

   const char *name;

   const char *ext;

   const char *meta;

   const void *data;

   size_t size;

   bool file_in_archive;

   bool persistent_data;
};

struct retro_game_geometry
{
   unsigned base_width;

   unsigned base_height;

   unsigned max_width;

   unsigned max_height;    /* Maximum possible height of game. */

   float    aspect_ratio;
};

struct retro_system_timing
{
   double fps;

   double sample_rate;
};

struct retro_system_av_info
{
   struct retro_game_geometry geometry;

   struct retro_system_timing timing;
};


struct retro_variable
{
   const char *key;

   const char *value;
};

struct retro_core_option_display
{
   const char *key;

   bool visible;
};

#define RETRO_NUM_CORE_OPTION_VALUES_MAX 128

struct retro_core_option_value
{
   const char *value;

   const char *label;
};

struct retro_core_option_definition
{
   const char *key;

   const char *desc;

   const char *info;

   struct retro_core_option_value values[RETRO_NUM_CORE_OPTION_VALUES_MAX];

   const char *default_value;
};

#ifdef __PS3__
#undef local
#endif

struct retro_core_options_intl
{
   struct retro_core_option_definition *us;

   struct retro_core_option_definition *local;
};

struct retro_core_option_v2_category
{
   const char *key;

   const char *desc;

   const char *info;
};

struct retro_core_option_v2_definition
{
   const char *key;

   const char *desc;

   const char *desc_categorized;

   const char *info;

   const char *info_categorized;

   const char *category_key;

   struct retro_core_option_value values[RETRO_NUM_CORE_OPTION_VALUES_MAX];

   const char *default_value;
};

struct retro_core_options_v2
{
   struct retro_core_option_v2_category *categories;

   struct retro_core_option_v2_definition *definitions;
};

struct retro_core_options_v2_intl
{
   struct retro_core_options_v2 *us;

   struct retro_core_options_v2 *local;
};

typedef bool (RETRO_CALLCONV *retro_core_options_update_display_callback_t)(void);

struct retro_core_options_update_display_callback
{
   retro_core_options_update_display_callback_t callback;
};


struct retro_game_info
{
   const char *path;       /* Path to game, UTF-8 encoded.
                            * Sometimes used as a reference for building other paths.
                            * May be NULL if game was loaded from stdin or similar,
                            * but in this case some cores will be unable to load `data`.
                            * So, it is preferable to fabricate something here instead
                            * of passing NULL, which will help more cores to succeed.
                            * retro_system_info::need_fullpath requires
                            * that this path is valid. */
   const void *data;       /* Memory buffer of loaded game. Will be NULL
                            * if need_fullpath was set. */
   size_t      size;       /* Size of memory buffer. */
   const char *meta;       /* String of implementation specific meta-data. */
};



#define RETRO_MEMORY_ACCESS_WRITE (1 << 0)

#define RETRO_MEMORY_ACCESS_READ (1 << 1)



#define RETRO_MEMORY_TYPE_CACHED (1 << 0)


struct retro_framebuffer
{
   void *data;

   unsigned width;

   unsigned height;

   size_t pitch;

   enum retro_pixel_format format;

   unsigned access_flags;

   unsigned memory_flags;
};



struct retro_fastforwarding_override
{
   float ratio;

   bool fastforward;

   bool notification;

   bool inhibit_toggle;
};


#define RETRO_THROTTLE_NONE              0

#define RETRO_THROTTLE_FRAME_STEPPING    1

#define RETRO_THROTTLE_FAST_FORWARD      2

#define RETRO_THROTTLE_SLOW_MOTION       3

#define RETRO_THROTTLE_REWINDING         4

#define RETRO_THROTTLE_VSYNC             5

#define RETRO_THROTTLE_UNBLOCKED         6

struct retro_throttle_state
{
   unsigned mode;

   float rate;
};


typedef struct retro_microphone retro_microphone_t;

typedef struct retro_microphone_params
{
   unsigned rate;
} retro_microphone_params_t;

typedef retro_microphone_t *(RETRO_CALLCONV *retro_open_mic_t)(const retro_microphone_params_t *params);

typedef void (RETRO_CALLCONV *retro_close_mic_t)(retro_microphone_t *microphone);

typedef bool (RETRO_CALLCONV *retro_get_mic_params_t)(const retro_microphone_t *microphone, retro_microphone_params_t *params);

typedef bool (RETRO_CALLCONV *retro_set_mic_state_t)(retro_microphone_t *microphone, bool state);

typedef bool (RETRO_CALLCONV *retro_get_mic_state_t)(const retro_microphone_t *microphone);

typedef int (RETRO_CALLCONV *retro_read_mic_t)(retro_microphone_t *microphone, int16_t* samples, size_t num_samples);

#define RETRO_MICROPHONE_INTERFACE_VERSION 1

struct retro_microphone_interface
{
   unsigned interface_version;

   retro_open_mic_t open_mic;

   retro_close_mic_t close_mic;

   retro_get_mic_params_t get_params;

   retro_set_mic_state_t set_mic_state;

   retro_get_mic_state_t get_mic_state;

   retro_read_mic_t read_mic;
};



enum retro_power_state
{
   RETRO_POWERSTATE_UNKNOWN = 0,

   RETRO_POWERSTATE_DISCHARGING,

   RETRO_POWERSTATE_CHARGING,

   RETRO_POWERSTATE_CHARGED,

   RETRO_POWERSTATE_PLUGGED_IN
};

#define RETRO_POWERSTATE_NO_ESTIMATE (-1)

struct retro_device_power
{
   enum retro_power_state state;

   int seconds;

   int8_t percent;
};



typedef bool (RETRO_CALLCONV *retro_environment_t)(unsigned cmd, void *data);

typedef void (RETRO_CALLCONV *retro_video_refresh_t)(const void *data, unsigned width,
      unsigned height, size_t pitch);

typedef void (RETRO_CALLCONV *retro_audio_sample_t)(int16_t left, int16_t right);

typedef size_t (RETRO_CALLCONV *retro_audio_sample_batch_t)(const int16_t *data,
      size_t frames);

typedef void (RETRO_CALLCONV *retro_input_poll_t)(void);

typedef int16_t (RETRO_CALLCONV *retro_input_state_t)(unsigned port, unsigned device,
      unsigned index, unsigned id);

RETRO_API void retro_set_environment(retro_environment_t cb);

RETRO_API void retro_set_video_refresh(retro_video_refresh_t cb);

RETRO_API void retro_set_audio_sample(retro_audio_sample_t cb);

RETRO_API void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb);

RETRO_API void retro_set_input_poll(retro_input_poll_t cb);

RETRO_API void retro_set_input_state(retro_input_state_t cb);


RETRO_API void retro_init(void);

RETRO_API void retro_deinit(void);

RETRO_API unsigned retro_api_version(void);

RETRO_API void retro_get_system_info(struct retro_system_info *info);

RETRO_API void retro_get_system_av_info(struct retro_system_av_info *info);

RETRO_API void retro_set_controller_port_device(unsigned port, unsigned device);

RETRO_API void retro_reset(void);

RETRO_API void retro_run(void);

RETRO_API size_t retro_serialize_size(void);

RETRO_API bool retro_serialize(void *data, size_t len);

RETRO_API bool retro_unserialize(const void *data, size_t len);

RETRO_API void retro_cheat_reset(void);

RETRO_API void retro_cheat_set(unsigned index, bool enabled, const char *code);

RETRO_API bool retro_load_game(const struct retro_game_info *game);

RETRO_API bool retro_load_game_special(
  unsigned game_type,
  const struct retro_game_info *info, size_t num_info
);

RETRO_API void retro_unload_game(void);

RETRO_API unsigned retro_get_region(void);

RETRO_API void *retro_get_memory_data(unsigned id);

RETRO_API size_t retro_get_memory_size(unsigned id);

#ifdef __cplusplus
}
#endif

#endif
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/libretro_deko3d.h
cat > 'src/goosestation-libretro/libretro_deko3d.h' <<'PATCHEND'
/* Copyright (C) 2010-2026 The RetroArch team
 *
 * ---------------------------------------------------------------------------------------------
 * The following license statement only applies to this libretro API header (libretro_deko3d.h)
 * ---------------------------------------------------------------------------------------------
 *
 * Permission is hereby granted, free of charge,
 * to any person obtaining a copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation the rights to
 * use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 * and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
 * INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 * WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

#ifndef LIBRETRO_DEKO3D_H__
#define LIBRETRO_DEKO3D_H__

#include <libretro.h>
#include <deko3d.h>

#define RETRO_HW_RENDER_INTERFACE_DEKO3D_VERSION 1

struct retro_deko3d_image
{
   const DkImage *image;
   unsigned width;
   unsigned height;
   unsigned src_x;
   unsigned src_y;
   unsigned image_width;
   unsigned image_height;
   float display_aspect_ratio;
};

typedef void (*retro_deko3d_set_image_t)(void *handle,
      const struct retro_deko3d_image *image,
      DkFence *acquire_fence,
      DkFence *release_fence);

typedef uint32_t (*retro_deko3d_get_sync_index_t)(void *handle);
typedef uint32_t (*retro_deko3d_get_sync_index_mask_t)(void *handle);

typedef void (*retro_deko3d_wait_sync_index_t)(void *handle);

typedef void (*retro_deko3d_lock_queue_t)(void *handle);
typedef void (*retro_deko3d_unlock_queue_t)(void *handle);

struct retro_hw_render_interface_deko3d
{
   enum retro_hw_render_interface_type interface_type;
   unsigned interface_version;

   void *handle;

   DkDevice device;

   DkQueue queue;

   retro_deko3d_set_image_t              set_image;
   retro_deko3d_get_sync_index_t         get_sync_index;
   retro_deko3d_get_sync_index_mask_t    get_sync_index_mask;
   retro_deko3d_wait_sync_index_t        wait_sync_index;
   retro_deko3d_lock_queue_t             lock_queue;
   retro_deko3d_unlock_queue_t           unlock_queue;
};

#endif
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/libretro_opengl_context.h
cat > 'src/goosestation-libretro/libretro_opengl_context.h' <<'PATCHEND'
/* Copyright (C) 2010-2026 The RetroArch team
 *
 * ---------------------------------------------------------------------------------------------
 * The following license statement only applies to this libretro API header (libretro_deko3d.h)
 * ---------------------------------------------------------------------------------------------
 *
 * Permission is hereby granted, free of charge,
 * to any person obtaining a copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation the rights to
 * use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 * and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
 * INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 * WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

#pragma once

#include "libretro.h"
#include "util/opengl_context.h"

class LibretroOpenGLContext final : public OpenGLContext
{
public:
  LibretroOpenGLContext(retro_hw_get_proc_address_t get_proc_address)
    : m_get_proc_address(get_proc_address)
  {
#ifdef __ANDROID__
    m_version = {Profile::ES, 3, 0};
#else
    m_version = {Profile::Core, 3, 3};
#endif
  }

  ~LibretroOpenGLContext() override = default;

  void* GetProcAddress(const char* name) override
  {
    return reinterpret_cast<void*>(m_get_proc_address(name));
  }

  SurfaceHandle CreateSurface(WindowInfo& wi, Error* error) override { return MAIN_SURFACE; }
  void DestroySurface(SurfaceHandle handle) override {}
  void ResizeSurface(WindowInfo& wi, SurfaceHandle handle) override {}
  bool SwapBuffers() override { return true; }
  bool IsCurrent() const override { return true; }
  bool MakeCurrent(SurfaceHandle surface, Error* error) override { return true; }
  bool DoneCurrent() override { return true; }
  bool SupportsNegativeSwapInterval() const override { return false; }
  bool SetSwapInterval(s32 interval, Error* error) override { return true; }

  std::unique_ptr<OpenGLContext> CreateSharedContext(WindowInfo& wi, SurfaceHandle* surface, Error* error) override
  {
    return nullptr;
  }

private:
  retro_hw_get_proc_address_t m_get_proc_address;
};
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/libretro_vulkan.h
cat > 'src/goosestation-libretro/libretro_vulkan.h' <<'PATCHEND'
/* Copyright (C) 2010-2020 The RetroArch team
 *
 * ---------------------------------------------------------------------------------------------
 * The following license statement only applies to this libretro API header (libretro_vulkan.h)
 * ---------------------------------------------------------------------------------------------
 *
 * Permission is hereby granted, free of charge,
 * to any person obtaining a copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation the rights to
 * use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 * and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
 * INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 * WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

#ifndef LIBRETRO_VULKAN_H__
#define LIBRETRO_VULKAN_H__

#include <libretro.h>
#include <vulkan/vulkan.h>

#define RETRO_HW_RENDER_INTERFACE_VULKAN_VERSION 5
#define RETRO_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_VULKAN_VERSION 2

struct retro_vulkan_image
{
   VkImageView image_view;
   VkImageLayout image_layout;
   VkImageViewCreateInfo create_info;
};

typedef void (*retro_vulkan_set_image_t)(void *handle,
      const struct retro_vulkan_image *image,
      uint32_t num_semaphores,
      const VkSemaphore *semaphores,
      uint32_t src_queue_family);

typedef uint32_t (*retro_vulkan_get_sync_index_t)(void *handle);
typedef uint32_t (*retro_vulkan_get_sync_index_mask_t)(void *handle);
typedef void (*retro_vulkan_set_command_buffers_t)(void *handle,
      uint32_t num_cmd,
      const VkCommandBuffer *cmd);
typedef void (*retro_vulkan_wait_sync_index_t)(void *handle);
typedef void (*retro_vulkan_lock_queue_t)(void *handle);
typedef void (*retro_vulkan_unlock_queue_t)(void *handle);
typedef void (*retro_vulkan_set_signal_semaphore_t)(void *handle, VkSemaphore semaphore);

typedef const VkApplicationInfo *(*retro_vulkan_get_application_info_t)(void);

struct retro_vulkan_context
{
   VkPhysicalDevice gpu;
   VkDevice device;
   VkQueue queue;
   uint32_t queue_family_index;
   VkQueue presentation_queue;
   uint32_t presentation_queue_family_index;
};

typedef bool (*retro_vulkan_create_device_t)(
      struct retro_vulkan_context *context,
      VkInstance instance,
      VkPhysicalDevice gpu,
      VkSurfaceKHR surface,
      PFN_vkGetInstanceProcAddr get_instance_proc_addr,
      const char **required_device_extensions,
      unsigned num_required_device_extensions,
      const char **required_device_layers,
      unsigned num_required_device_layers,
      const VkPhysicalDeviceFeatures *required_features);

typedef void (*retro_vulkan_destroy_device_t)(void);

typedef VkInstance (*retro_vulkan_create_instance_wrapper_t)(
      void *opaque, const VkInstanceCreateInfo *create_info);

typedef VkInstance (*retro_vulkan_create_instance_t)(
      PFN_vkGetInstanceProcAddr get_instance_proc_addr,
      const VkApplicationInfo *app,
      retro_vulkan_create_instance_wrapper_t create_instance_wrapper,
      void *opaque);

typedef VkDevice (*retro_vulkan_create_device_wrapper_t)(
      VkPhysicalDevice gpu, void *opaque,
      const VkDeviceCreateInfo *create_info);

typedef bool (*retro_vulkan_create_device2_t)(
      struct retro_vulkan_context *context,
      VkInstance instance,
      VkPhysicalDevice gpu,
      VkSurfaceKHR surface,
      PFN_vkGetInstanceProcAddr get_instance_proc_addr,
      retro_vulkan_create_device_wrapper_t create_device_wrapper,
      void *opaque);


struct retro_hw_render_context_negotiation_interface_vulkan
{
   enum retro_hw_render_context_negotiation_interface_type interface_type;
   unsigned interface_version;

   retro_vulkan_get_application_info_t get_application_info;

   retro_vulkan_create_device_t create_device;

   retro_vulkan_destroy_device_t destroy_device;


   retro_vulkan_create_instance_t create_instance;

   retro_vulkan_create_device2_t create_device2;
};

struct retro_hw_render_interface_vulkan
{
   enum retro_hw_render_interface_type interface_type;
   unsigned interface_version;

   void *handle;

   VkInstance instance;
   VkPhysicalDevice gpu;
   VkDevice device;

   PFN_vkGetDeviceProcAddr get_device_proc_addr;
   PFN_vkGetInstanceProcAddr get_instance_proc_addr;

   VkQueue queue;
   unsigned queue_index;

   retro_vulkan_set_image_t set_image;

   retro_vulkan_get_sync_index_t get_sync_index;

   retro_vulkan_get_sync_index_mask_t get_sync_index_mask;

   retro_vulkan_set_command_buffers_t set_command_buffers;

   retro_vulkan_wait_sync_index_t wait_sync_index;

   retro_vulkan_lock_queue_t lock_queue;
   retro_vulkan_unlock_queue_t unlock_queue;

   retro_vulkan_set_signal_semaphore_t set_signal_semaphore;
};

#endif
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/link.T
cat > 'src/goosestation-libretro/link.T' <<'PATCHEND'
{
  global: retro_*;
  local: *;
};
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/link.exp
cat > 'src/goosestation-libretro/link.exp' <<'PATCHEND'
_retro_*
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/main.cpp
cat > 'src/goosestation-libretro/main.cpp' <<'PATCHEND'
/* Copyright (C) 2010-2026 The RetroArch team
 *
 * ---------------------------------------------------------------------------------------------
 * The following license statement only applies to this libretro API header (libretro_deko3d.h)
 * ---------------------------------------------------------------------------------------------
 *
 * Permission is hereby granted, free of charge,
 * to any person obtaining a copy of this software and associated documentation files (the "Software"),
 * to deal in the Software without restriction, including without limitation the rights to
 * use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software,
 * and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED,
 * INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
 * IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 * WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
 */

#include "libretro.h"
#include <cstdio>
#include <ctime>
#include "version.h"

#include "core/bus.h"
#include "core/cheats.h"
#include "core/controller.h"
#include "core/core.h"
#include "core/core_private.h"
#include "core/performance_counters.h"
#include "core/cpu_code_cache.h"
#include "core/cpu_core.h"
#include "core/cpu_pgxp.h"
#include "util/page_fault_handler.h"
#include "core/timing_event.h"
#include "core/fullscreenui.h"
#include "core/game_database.h"
#include "core/game_list.h"
#include "core/gpu.h"
#include "core/gpu_backend.h"
#include "core/gpu_types.h"
#include "core/host.h"
#include "core/spu.h"
#include "core/cdrom.h"
#include "core/system.h"
#include "core/system_private.h"
#include "core/skip_engine.h"
#include "core/skip_trainer.h"
#include "core/video_presenter.h"
#include "core/video_thread.h"
#include "core/video_thread_private.h"

#include "scmversion/scmversion.h"

#include "util/audio_stream.h"
#include "util/core_audio_stream.h"
#ifdef __SWITCH__
#include "util/deko3d_device.h"
#include "util/deko3d_texture.h"
#include "libretro_deko3d.h"
#endif
#include "util/gpu_device.h"
#include "util/imgui_manager.h"
#include "util/input_manager.h"
#ifdef ENABLE_OPENGL
#include "util/opengl_device.h"
#include "util/opengl_texture.h"
#endif
#include "util/translation.h"
#include "util/window_info.h"

#ifdef ENABLE_OPENGL
#include "libretro_opengl_context.h"
#endif

#ifdef ENABLE_VULKAN
#include "util/vulkan_headers.h"  // must come first — defines VK_NO_PROTOTYPES before vulkan.h
#include "libretro_vulkan.h"
#include "util/vulkan_device.h"
#include "util/vulkan_loader.h"
#include "util/vulkan_texture.h"
#endif

#include "util/cd_image.h"
#include "util/compress_helpers.h"

#include "core/analog_controller.h"
#include "core/digital_controller.h"
#include "core/ddgo_controller.h"
#include "core/guncon.h"
#include "core/jogcon.h"
#include "core/justifier.h"
#include "core/negcon.h"
#include "core/negcon_rumble.h"
#include "core/playstation_mouse.h"
#include "core/save_state_version.h"

#include "common/assert.h"
#include "common/memmap.h"
#include "common/error.h"
#include "common/file_system.h"
#include "common/log.h"
#include "common/path.h"
#include "common/string_util.h"
#include "common/threading.h"
#include "common/time_helpers.h"

#include "fmt/format.h"

#include <array>
#include <cstring>
#include <deque>
#include <mutex>
#include <numeric>
#include <vector>

#if defined(__SWITCH__) && defined(__aarch64__)
#include <arm_neon.h>
#endif

LOG_CHANNEL(Host);


static retro_environment_t s_environment_callback;
static retro_video_refresh_t s_video_refresh_callback;
static retro_audio_sample_t s_audio_sample_callback;
static retro_audio_sample_batch_t s_audio_sample_batch_callback;
static retro_input_poll_t s_input_poll_callback;
static retro_input_state_t s_input_state_callback;
static retro_log_printf_t s_log_callback;
static retro_rumble_interface s_rumble_interface = {};

static retro_core_option_v2_definition* s_static_option_defs = nullptr;
static retro_core_option_v2_category* s_static_option_cats = nullptr;
static std::vector<retro_core_option_v2_definition> s_dynamic_option_defs;
static std::vector<std::string> s_rule_option_keys;    // "goosestation_skip_rule_<serial>_<i>"
static std::vector<std::string> s_rule_option_labels;  // "Rule: <name>"
static retro_core_options_v2 s_dynamic_core_options = {};


namespace LibretroHost {

static bool s_system_initialized = false;
static bool s_core_initialized = false;
static bool s_game_loaded = false;
static bool s_sync_options_display_pending = false;
static ConsoleRegion s_console_region = ConsoleRegion::NTSC_U;
static bool s_frame_done = false;
static bool s_shutdown_requested = false;
static u32 s_internal_runahead_frames = 0;
static bool s_internal_runahead_analog = false;  // also replay on analog-stick changes
static bool s_ra_runahead_conflict = false;      // frontend run-ahead/rewind seen while internal is on
static int s_analog_enabled_last = -1;
static u32 s_ir_ring_head = 0;     // next memory-state slot to write (FIFO over the bridge ring)
static u32 s_ir_ring_count = 0;    // number of valid states currently held
static u32 s_ir_input_digest = 0;  // hash of the previous frame's digital input
static bool s_ir_have_digest = false;
static bool s_supports_input_bitmasks = false;

enum class LightgunMouseAction : u8 { None, Trigger, ShootOffscreen, A, B, Start, Back };

enum MouseClickSource : u8 {
  MCS_LEFT, MCS_RIGHT, MCS_MIDDLE, MCS_BUTTON4, MCS_BUTTON5,
  MCS_WHEELUP, MCS_WHEELDOWN, MCS_HWHEELUP, MCS_HWHEELDOWN, MCS_COUNT
};
static constexpr unsigned k_mouse_click_ids[MCS_COUNT] = {
  RETRO_DEVICE_ID_MOUSE_LEFT,          RETRO_DEVICE_ID_MOUSE_RIGHT,         RETRO_DEVICE_ID_MOUSE_MIDDLE,
  RETRO_DEVICE_ID_MOUSE_BUTTON_4,      RETRO_DEVICE_ID_MOUSE_BUTTON_5,
  RETRO_DEVICE_ID_MOUSE_WHEELUP,       RETRO_DEVICE_ID_MOUSE_WHEELDOWN,
  RETRO_DEVICE_ID_MOUSE_HORIZ_WHEELUP, RETRO_DEVICE_ID_MOUSE_HORIZ_WHEELDOWN,
};
static constexpr bool k_mouse_click_momentary[MCS_COUNT] = {
  false, false, false, false, false, true, true, true, true
};
static constexpr u8 k_wheel_latch_frames = 6; // hold a wheel-driven action briefly so a single notch registers

static LightgunMouseAction s_guncon_click[MCS_COUNT] = {
  LightgunMouseAction::Trigger, LightgunMouseAction::A, LightgunMouseAction::ShootOffscreen};
static LightgunMouseAction s_justifier_click[MCS_COUNT] = {
  LightgunMouseAction::Trigger, LightgunMouseAction::ShootOffscreen, LightgunMouseAction::None};
static u8 s_mouse_click_latch[NUM_CONTROLLER_AND_CARD_PORTS][MCS_COUNT] = {};

static bool ReadMouseClickSource(u32 port, u8 src)
{
  const bool raw = s_input_state_callback(port, RETRO_DEVICE_MOUSE, 0, k_mouse_click_ids[src]) != 0;
  if (!k_mouse_click_momentary[src])
    return raw;

  u8& latch = s_mouse_click_latch[port][src];
  if (raw)
    latch = k_wheel_latch_frames;
  else if (latch > 0)
    latch--;
  return latch > 0;
}
static std::string s_system_directory;
static std::string s_save_directory;
static std::string s_core_assets_directory;

static std::mutex s_core_events_mutex;
static std::deque<std::pair<std::function<void()>, bool>> s_core_events;
static std::condition_variable s_core_events_done;
static u32 s_blocking_events_pending = 0;

static std::vector<s16> s_audio_buffer;
static constexpr u32 AUDIO_BUFFER_MAX_FRAMES = 2048;

static std::vector<u32> s_video_framebuffer;
static std::vector<u8> s_save_state_buffer;

static bool s_hw_render_enabled = false;
static std::string s_boot_renderer; // renderer active at load time; changes require restart
static retro_hw_render_callback s_hw_render_callback = {};
static bool s_hw_context_valid = false;
static bool s_deferred_boot_pending = false;
static std::string s_deferred_boot_path;
static std::string s_boot_exe_override;
static constexpr unsigned EXE_DISC_SUBSYSTEM_ID = 1;

static int s_analog_toggle_combo = 0;
static bool s_analog_combo_active[NUM_CONTROLLER_AND_CARD_PORTS] = {};
static bool s_context_lost = false;
static bool (*s_update_options_display)() = nullptr;
static int16_t s_mouse_pointer_x[NUM_CONTROLLER_AND_CARD_PORTS] = {};
static int16_t s_mouse_pointer_y[NUM_CONTROLLER_AND_CARD_PORTS] = {};
static bool s_mouse_pointer_active[NUM_CONTROLLER_AND_CARD_PORTS] = {};
#ifdef __SWITCH__
static bool s_deko3d_hw_path_enabled = false;
static const retro_hw_render_interface_deko3d* s_deko3d_iface = nullptr;
#endif

static GLuint s_display_program = 0;
static GLuint s_display_vao = 0;
static GLint s_display_uniform_src_rect = -1;
static GLuint s_display_nearest_sampler = 0;
static GLuint s_display_linear_sampler = 0;

static u32 s_last_geometry_width = 0;
static u32 s_last_geometry_height = 0;

static float s_last_aspect_ratio = 4.0f / 3.0f;
static double s_last_fps = 0.0;
static bool s_av_info_live = false;
enum class FMVMode : u8
{
  Off,
  Fit4_3,
  Zoom16_9
};
static FMVMode s_fmv_mode = FMVMode::Off;

enum class InternalFPSDisplay : u8
{
  Off,
  Simple,   // "29.97 FPS"
  Detailed, // adds the console refresh rate the game is flipping against
  Graph     // adds a rolling sparkline of the last few seconds
};
static InternalFPSDisplay s_internal_fps_display = InternalFPSDisplay::Off;

static constexpr u32 INTERNAL_FPS_GRAPH_COLUMNS = 48;
static constexpr u32 INTERNAL_FPS_GRAPH_STRIDE = 4;
static float s_internal_fps_graph[INTERNAL_FPS_GRAPH_COLUMNS] = {};
static u32 s_internal_fps_graph_head = 0;
static u32 s_internal_fps_graph_columns = 0;
static float s_internal_fps_accumulator = 0.0f;
static u32 s_internal_fps_accumulated = 0;

#ifdef ENABLE_VULKAN
static bool s_using_vulkan_renderer = false;
static const retro_hw_render_interface_vulkan* s_vulkan_render_interface = nullptr;
static VkInstance s_vulkan_instance = VK_NULL_HANDLE;
static VkPhysicalDevice s_vulkan_physical_device = VK_NULL_HANDLE;
static VkDevice s_vulkan_device = VK_NULL_HANDLE;
static VkQueue s_vulkan_queue = VK_NULL_HANDLE;
static u32 s_vulkan_queue_family_index = 0;

static VkImage s_vulkan_presentation_image = VK_NULL_HANDLE;
static VkDeviceMemory s_vulkan_presentation_memory = VK_NULL_HANDLE;
static VkImageView s_vulkan_presentation_view = VK_NULL_HANDLE;
static u32 s_vulkan_presentation_width = 0;
static u32 s_vulkan_presentation_height = 0;
static retro_vulkan_image s_vulkan_retro_image = {};
#endif

struct DiskControlInfo
{
  bool has_sub_images = false;
  u32 image_index = 0;
  u32 image_count = 0;
  std::vector<std::string> image_paths;
  std::vector<std::string> image_labels;
  bool ejected = false;
};
static DiskControlInfo s_disk_control;

static void ProcessCoreThreadEvents();
static bool InitializeFoldersAndConfig(Error* error);
static void UpdateControllers();
static void UpdateVariables(bool force = false);
static void PushCoreOptions(); // (re)submit core options, appending the current game's per-rule toggles
static void SetControllerInfo();
static void SetInputDescriptors();
static void PushVideoFrame();
static void PushHWVideoFrame();
#ifdef __SWITCH__
static void PushDeko3DVideoFrame();
static void PushDeko3DHWVideoFrame();
static bool SetupDeko3DHWRender();
static void RETRO_CALLCONV Deko3DHWContextReset();
static void RETRO_CALLCONV Deko3DHWContextDestroy();
#endif
static void PushAudioSamples(bool forward = true);
static void ExecuteWithInternalRunahead();
static void SyncAnalogModeOption();
static void RETRO_CALLCONV HWContextReset();
static void RETRO_CALLCONV HWContextDestroy();
static bool SetupHWRender();
static void CreateDisplayGLResources();
static void DestroyDisplayGLResources();

#ifdef ENABLE_VULKAN
static bool SetupVulkanHWRender();
static void RETRO_CALLCONV VulkanHWContextReset();
static void RETRO_CALLCONV VulkanHWContextDestroy();
static void PushVulkanHWVideoFrame();
static void DestroyVulkanPresentationImage();
static void EnsureVulkanPresentationImage(u32 width, u32 height);
#endif

static float GetHardwareFrameRate()
{
  const bool console_pal = System::IsValid() ? System::IsPALRegion() : (s_console_region == ConsoleRegion::PAL);
  bool timing_pal = console_pal;
  double multiplier = 1.0;
  switch (g_settings.gpu_force_video_timing)
  {
    case ForceVideoTimingMode::NTSC:
      timing_pal = false;
      break;
    case ForceVideoTimingMode::PAL:
      timing_pal = true;
      break;
    case ForceVideoTimingMode::Autox2:
      multiplier = 2.0;
      break;
    case ForceVideoTimingMode::NTSCx2:
      timing_pal = false;
      multiplier = 2.0;
      break;
    case ForceVideoTimingMode::PALx2:
      timing_pal = true;
      multiplier = 2.0;
      break;
    default:
      break;
  }

  const double clock = console_pal ? 53203425.0 : 53693175.0;
  const double ticks_per_frame = timing_pal ? (3406.0 * 314.0) : (3413.0 * 263.0);
  return static_cast<float>((clock * multiplier) / ticks_per_frame);
}

static int QueryAudioVideoEnable()
{
  int mask = RETRO_AV_ENABLE_VIDEO | RETRO_AV_ENABLE_AUDIO;
  if (s_environment_callback)
    s_environment_callback(RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE, &mask);
  return mask;
}

static void DrawInternalFPS()
{
  if (s_internal_fps_display == InternalFPSDisplay::Off || !s_environment_callback || !System::IsValid())
    return;

  const float fps = System::GetInternalFPS();
  const float refresh = System::GetVideoFrameRate();

  constexpr size_t GRAPH_BYTES = INTERNAL_FPS_GRAPH_COLUMNS * 3 + 1; // glyphs + the newline
  constexpr size_t HEADER_BYTES = 48;
  char buf[HEADER_BYTES + GRAPH_BYTES + 1];
  const int written = (s_internal_fps_display == InternalFPSDisplay::Simple) ?
                        std::snprintf(buf, HEADER_BYTES, "%.2f FPS", fps) :
                        std::snprintf(buf, HEADER_BYTES, "%.2f FPS / %.2f Hz", fps, refresh);
  if (written < 0) [[unlikely]]
    return;
  const size_t len = std::min(static_cast<size_t>(written), HEADER_BYTES - 1);

  if (s_internal_fps_display == InternalFPSDisplay::Graph)
  {
    s_internal_fps_accumulator += fps;
    if (++s_internal_fps_accumulated == INTERNAL_FPS_GRAPH_STRIDE)
    {
      s_internal_fps_graph[s_internal_fps_graph_head] =
        s_internal_fps_accumulator / static_cast<float>(INTERNAL_FPS_GRAPH_STRIDE);
      s_internal_fps_graph_head = (s_internal_fps_graph_head + 1) % INTERNAL_FPS_GRAPH_COLUMNS;
      s_internal_fps_graph_columns =
        std::min<u32>(s_internal_fps_graph_columns + 1, INTERNAL_FPS_GRAPH_COLUMNS);
      s_internal_fps_accumulator = 0.0f;
      s_internal_fps_accumulated = 0;
    }

    const float scale = (refresh > 1.0f) ? (8.0f / refresh) : 0.0f;
    char* out = buf + len;
    *out++ = '\n';
    for (u32 i = 0; i < s_internal_fps_graph_columns; i++)
    {
      const u32 index =
        (s_internal_fps_graph_head + INTERNAL_FPS_GRAPH_COLUMNS - s_internal_fps_graph_columns + i) %
        INTERNAL_FPS_GRAPH_COLUMNS;
      const int level = std::clamp(static_cast<int>(s_internal_fps_graph[index] * scale + 0.5f), 1, 8);

      *out++ = '\xe2';
      *out++ = '\x96';
      *out++ = static_cast<char>(0x80 + level);
    }
    *out = '\0';
  }

  struct retro_message_ext m = {};
  m.msg = buf;
  m.duration = 500; // re-sent every frame; short enough that it clears promptly when switched off
  m.priority = 2;   // below the trainer report, which shares the single STATUS slot
  m.level = RETRO_LOG_INFO;
  m.target = RETRO_MESSAGE_TARGET_OSD;
  m.type = RETRO_MESSAGE_TYPE_STATUS;
  s_environment_callback(RETRO_ENVIRONMENT_SET_MESSAGE_EXT, &m);
}

} // namespace LibretroHost

namespace Trainer { void SetPadHotkeys(bool enabled); static void ShowMessage(const char* text); }

static void LibretroLog(retro_log_level level, const char* fmt, ...);

static bool PerformDeferredBoot()
{
  LibretroHost::UpdateVariables(true);

  {
    struct retro_system_av_info pre;
    retro_get_system_av_info(&pre);
    LibretroHost::s_last_geometry_width = pre.geometry.base_width;
    LibretroHost::s_last_geometry_height = pre.geometry.base_height;
    LibretroHost::s_last_aspect_ratio = pre.geometry.aspect_ratio;
    LibretroHost::s_last_fps = pre.timing.fps;
  }

  SystemBootParameters params;
  params.path = LibretroHost::s_deferred_boot_path;
  params.override_exe = LibretroHost::s_boot_exe_override;
  params.media_playlist_index = LibretroHost::s_disk_control.image_index;

  Error error;
  if (System::BootSystem(std::move(params), &error) != System::BootResult::Success)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] BootSystem() failed: %s\n", error.GetDescription().c_str());
    LibretroHost::s_deferred_boot_pending = false;
    LibretroHost::s_deferred_boot_path.clear();
    return false;
  }

  if (!LibretroHost::s_deferred_boot_path.empty() && System::HasMediaSubImages())
  {
    LibretroHost::s_disk_control.has_sub_images = true;
    LibretroHost::s_disk_control.image_index = System::GetMediaSubImageIndex();
    LibretroHost::s_disk_control.image_count = System::GetMediaSubImageCount();
    LibretroHost::s_disk_control.image_paths.clear();
    LibretroHost::s_disk_control.image_labels.clear();
    for (u32 i = 0; i < LibretroHost::s_disk_control.image_count; i++)
    {
      const std::string sub_path = System::GetMediaSubImagePath(i);
      LibretroHost::s_disk_control.image_paths.push_back(sub_path.empty() ? LibretroHost::s_deferred_boot_path : sub_path);
      LibretroHost::s_disk_control.image_labels.push_back(System::GetMediaSubImageTitle(i));
    }
  }

  LibretroHost::s_deferred_boot_pending = false;
  LibretroHost::s_deferred_boot_path.clear();
  LibretroHost::s_game_loaded = true;
  LibretroHost::s_analog_enabled_last = -1; // re-sync the Analog Enabled option to this game's boot state
  LibretroHost::s_sync_options_display_pending = true;

  LibretroHost::s_save_state_buffer.resize(System::GetMaxSaveStateSize(g_settings.cpu_enable_8mb_ram, g_settings.gpu_texture_cache));

  {
    struct retro_system_av_info avi;
    retro_get_system_av_info(&avi);
    const bool timing_changed = (avi.timing.fps != LibretroHost::s_last_fps);
    const bool geometry_changed = (avi.geometry.base_width != LibretroHost::s_last_geometry_width ||
                                   avi.geometry.base_height != LibretroHost::s_last_geometry_height ||
                                   avi.geometry.aspect_ratio != LibretroHost::s_last_aspect_ratio);
    if (timing_changed)
      s_environment_callback(RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO, &avi);
    else if (geometry_changed)
      s_environment_callback(RETRO_ENVIRONMENT_SET_GEOMETRY, &avi.geometry);
    LibretroHost::s_last_geometry_width = avi.geometry.base_width;
    LibretroHost::s_last_geometry_height = avi.geometry.base_height;
    LibretroHost::s_last_aspect_ratio = avi.geometry.aspect_ratio;
    LibretroHost::s_last_fps = avi.timing.fps;
    LibretroHost::s_av_info_live = true;
  }

  return true;
}

static float GetDisplayAspectRatioFloat(u32 content_w, u32 content_h)
{
  if (g_settings.display_force_4_3_for_24bit && GPU::IsDisplayAreaColorDepth24())
    return (LibretroHost::s_fmv_mode == LibretroHost::FMVMode::Zoom16_9) ? (16.0f / 9.0f) : (4.0f / 3.0f);

  if (g_settings.gpu_widescreen_hack && g_settings.display_aspect_ratio == DisplayAspectRatio::Auto())
    return 16.0f / 9.0f;

  const float par = GPU::ComputePixelAspectRatio();
  return static_cast<float>(content_w) / static_cast<float>(content_h) * par;
}

static std::pair<u32, u32> GetFMVCrop(u32 width, u32 height)
{
  if (LibretroHost::s_fmv_mode != LibretroHost::FMVMode::Zoom16_9 || !GPU::IsDisplayAreaColorDepth24())
    return {0, 0};

  const u32 content_h = (width * 9 + 8) / 16;
  if (content_h >= height)
    return {0, 0};
  const u32 total_bar = height - content_h;
  return {total_bar / 2, total_bar - total_bar / 2};
}

static u32 GetHWPresentationScaleLimit([[maybe_unused]] bool deko3d = false)
{
#ifdef __ANDROID__
  return 8;
#elif defined(__SWITCH__)
  return deko3d ? 8 : 4;
#else
  return 16;
#endif
}

static bool LimitHWPresentationSize(u32 source_width, u32 source_height, u32* frame_width, u32* frame_height)
{
  const GSVector4i& active_rect = VideoPresenter::GetVideoActiveRect();
  const u32 native_width = (active_rect.width() > 0) ? static_cast<u32>(active_rect.width()) :
                                                       std::max(LibretroHost::s_last_geometry_width, 1u);
  const u32 native_height = (active_rect.height() > 0) ? static_cast<u32>(active_rect.height()) :
                                                         std::max(LibretroHost::s_last_geometry_height, 1u);
  const u32 scale_limit = GetHWPresentationScaleLimit();
  const u32 max_width = native_width * scale_limit;
  const u32 max_height = native_height * scale_limit;

  *frame_width = source_width;
  *frame_height = source_height;
  const bool downsampled = (source_width > max_width || source_height > max_height);
  if (downsampled && *frame_width > max_width)
  {
    *frame_height = static_cast<u32>(std::max<u64>(
      1, (static_cast<u64>(*frame_height) * max_width) / *frame_width));
    *frame_width = max_width;
  }
  if (downsampled && *frame_height > max_height)
  {
    *frame_width = static_cast<u32>(std::max<u64>(
      1, (static_cast<u64>(*frame_width) * max_height) / *frame_height));
    *frame_height = max_height;
  }

  static u32 last_source_width = 0;
  static u32 last_source_height = 0;
  static u32 last_frame_width = 0;
  static u32 last_frame_height = 0;
  if (source_width != last_source_width || source_height != last_source_height ||
      *frame_width != last_frame_width || *frame_height != last_frame_height)
  {
    LibretroLog(RETRO_LOG_INFO,
                "[GooseStation] HW presentation: presenter %ux%u -> frontend %ux%u (%s %ux limit)\n",
                source_width, source_height, *frame_width, *frame_height,
                downsampled ? "capped at" : "within", scale_limit);
    last_source_width = source_width;
    last_source_height = source_height;
    last_frame_width = *frame_width;
    last_frame_height = *frame_height;
  }

  return downsampled;
}


static void LibretroLog(retro_log_level level, const char* fmt, ...)
{
  if (!s_log_callback)
    return;

  va_list args;
  va_start(args, fmt);
  char buf[2048];
  std::vsnprintf(buf, sizeof(buf), fmt, args);
  va_end(args);
  s_log_callback(level, "%s", buf);
}

static void DuckStationLogCallback(void* pUserParam, Log::MessageCategory cat,
                                   const char* functionName, std::string_view message)
{
  if (!s_log_callback || message.empty())
    return;

  static constexpr retro_log_level s_level_map[] = {
    RETRO_LOG_DEBUG, // None
    RETRO_LOG_ERROR, // Error
    RETRO_LOG_WARN,  // Warning
    RETRO_LOG_INFO,  // Info
    RETRO_LOG_DEBUG, // Verbose
    RETRO_LOG_DEBUG, // Dev
    RETRO_LOG_DEBUG, // Debug
    RETRO_LOG_DEBUG, // Trace
  };

  const Log::Level level = Log::UnpackLevel(cat);
  const Log::Channel channel = Log::UnpackChannel(cat);
  const retro_log_level retro_level = s_level_map[static_cast<size_t>(level)];
  s_log_callback(retro_level, "[GooseStation] %s: %.*s\n",
                 Log::GetChannelName(channel),
                 static_cast<int>(message.size()), message.data());
}

static bool GetVariable(const char* key, const char** value)
{
  retro_variable var = {key, nullptr};
  if (!s_environment_callback(RETRO_ENVIRONMENT_GET_VARIABLE, &var) || !var.value)
    return false;
  *value = var.value;
  return true;
}

[[maybe_unused]] static std::string GetVariableString(const char* key, const char* default_value = "")
{
  const char* value;
  return GetVariable(key, &value) ? std::string(value) : std::string(default_value);
}


namespace LibretroEmbeddedResources {
extern const unsigned char s_gamedb_yaml_zst[];
extern const size_t s_gamedb_yaml_zst_size;
extern const unsigned long long s_gamedb_yaml_hash;
extern const unsigned char s_discsets_yaml_zst[];
extern const size_t s_discsets_yaml_zst_size;
extern const unsigned long long s_discsets_yaml_hash;
} // namespace LibretroEmbeddedResources

namespace {
struct EmbeddedResource
{
  std::string_view filename;
  const unsigned char* data;
  const size_t* size;
  const unsigned long long* hash;
};
} // namespace

static const EmbeddedResource* FindEmbeddedResource(std::string_view filename)
{
  static constexpr EmbeddedResource s_embedded_resources[] = {
    {"gamedb.yaml", LibretroEmbeddedResources::s_gamedb_yaml_zst, &LibretroEmbeddedResources::s_gamedb_yaml_zst_size,
     &LibretroEmbeddedResources::s_gamedb_yaml_hash},
    {"discsets.yaml", LibretroEmbeddedResources::s_discsets_yaml_zst,
     &LibretroEmbeddedResources::s_discsets_yaml_zst_size, &LibretroEmbeddedResources::s_discsets_yaml_hash},
  };

  for (const EmbeddedResource& res : s_embedded_resources)
  {
    if (res.filename == filename)
      return &res;
  }
  return nullptr;
}

std::optional<DynamicHeapArray<u8>> Host::ReadResourceFile(std::string_view filename, Error* error)
{
  if (const EmbeddedResource* res = FindEmbeddedResource(filename))
  {
    return CompressHelpers::DecompressBuffer(CompressHelpers::CompressType::Zstandard,
                                             std::span<const u8>(res->data, *res->size), std::nullopt, error);
  }

  const std::string path(Path::Combine(EmuFolders::Resources, filename));
  return FileSystem::ReadBinaryFile(path.c_str(), error);
}

std::optional<std::time_t> Host::GetResourceFileTimestamp(std::string_view filename)
{
  if (const EmbeddedResource* res = FindEmbeddedResource(filename))
    return static_cast<std::time_t>(*res->hash);

  const std::string path(Path::Combine(EmuFolders::Resources, filename));
  FILESYSTEM_STAT_DATA sd;
  if (!FileSystem::StatFile(path.c_str(), &sd))
    return std::nullopt;
  return sd.ModificationTime;
}


void Host::ReportFatalError(std::string_view title, std::string_view message)
{
  LibretroLog(RETRO_LOG_ERROR, "[GooseStation] FATAL: %.*s: %.*s\n",
              static_cast<int>(title.size()), title.data(),
              static_cast<int>(message.size()), message.data());
  abort();
}

void Host::ReportErrorAsync(std::string_view title, std::string_view message)
{
  LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Error: %.*s: %.*s\n",
              static_cast<int>(title.size()), title.data(),
              static_cast<int>(message.size()), message.data());
}

void Host::ReportStatusMessage(std::string_view message)
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] %.*s\n",
              static_cast<int>(message.size()), message.data());
}

void Host::ConfirmMessageAsync(std::string_view icon, std::string_view title, std::string_view message,
                               ConfirmMessageAsyncCallback callback, std::string_view yes_text,
                               std::string_view no_text)
{
  LibretroLog(RETRO_LOG_WARN, "[GooseStation] Confirm: %.*s: %.*s\n",
              static_cast<int>(title.size()), title.data(),
              static_cast<int>(message.size()), message.data());
  callback(true);
}


s32 Host::Internal::GetTranslatedStringImpl(std::string_view context, std::string_view msg,
                                            std::string_view disambiguation, char* tbuf, size_t tbuf_space)
{
  if (msg.size() > tbuf_space)
    return -1;
  if (msg.empty())
    return 0;
  std::memcpy(tbuf, msg.data(), msg.size());
  return static_cast<s32>(msg.size());
}

std::string Host::TranslatePluralToString(const char* context, const char* msg, const char* disambiguation, int count)
{
  TinyString count_str = TinyString::from_format("{}", count);
  std::string ret(msg);
  for (;;)
  {
    std::string::size_type pos = ret.find("%n");
    if (pos == std::string::npos)
      break;
    ret.replace(pos, 2, count_str.view());
  }
  return ret;
}

SmallString Host::TranslatePluralToSmallString(const char* context, const char* msg, const char* disambiguation,
                                               int count)
{
  SmallString ret(msg);
  ret.replace("%n", TinyString::from_format("{}", count));
  return ret;
}

TinyString Host::TranslatePluralToTinyString(const char* context, const char* msg, const char* disambiguation,
                                             int count)
{
  TinyString ret(msg);
  ret.replace("%n", TinyString::from_format("{}", count));
  return ret;
}

static TinyString FormatDateOrTime(const char* format, std::time_t timestamp)
{
  TinyString ret;
  if (const std::optional<std::tm> ltime = Common::LocalTime(timestamp))
    ret.resize(static_cast<u32>(std::strftime(ret.data(), ret.buffer_size(), format, &ltime.value())));
  else
    ret = "Invalid";

  return ret;
}

TinyString Host::FormatDate(std::time_t timestamp, bool long_format)
{
  return FormatDateOrTime(long_format ? "%A %B %e %Y" : "%x", timestamp);
}

TinyString Host::FormatTime(std::time_t timestamp, bool long_format)
{
  return FormatDateOrTime("%X", timestamp);
}

TinyString Host::FormatDateTime(std::time_t timestamp, bool long_format)
{
  return FormatDateOrTime(long_format ? "%c" : "%X %x", timestamp);
}


void Host::RunOnCoreThread(std::function<void()> function, bool block)
{
  if (block)
  {
    function();
    return;
  }

  using namespace LibretroHost;
  std::unique_lock lock(s_core_events_mutex);
  s_core_events.emplace_back(std::move(function), false);
}

void Host::RunOnUIThread(std::function<void()> function, bool block)
{
  RunOnCoreThread(std::move(function), block);
}



void Host::CommitBaseSettingChanges()
{
}

void Host::OnSettingsReloaded()
{
  static u32 s_last_resolution_scale = 0;
  static GPUDownsampleMode s_last_downsample_mode = GPUDownsampleMode::Disabled;
  static u8 s_last_downsample_scale = 1;

  if (LibretroHost::s_hw_render_enabled &&
      (g_settings.gpu_resolution_scale != s_last_resolution_scale ||
       g_settings.gpu_downsample_mode != s_last_downsample_mode ||
       g_settings.gpu_downsample_scale != s_last_downsample_scale))
  {
    const bool first_set = (s_last_resolution_scale == 0);
    s_last_resolution_scale = g_settings.gpu_resolution_scale;
    s_last_downsample_mode = g_settings.gpu_downsample_mode;
    s_last_downsample_scale = g_settings.gpu_downsample_scale;
    if (!first_set)
    {
      struct retro_system_av_info avi;
      retro_get_system_av_info(&avi);
      s_environment_callback(RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO, &avi);
      LibretroHost::s_last_geometry_width = avi.geometry.base_width;
      LibretroHost::s_last_geometry_height = avi.geometry.base_height;
      LibretroHost::s_last_fps = avi.timing.fps;
    }
  }

  if (LibretroHost::s_av_info_live && System::IsValid())
  {
    struct retro_system_av_info avi;
    retro_get_system_av_info(&avi);
    if (avi.timing.fps != LibretroHost::s_last_fps)
    {
      LibretroHost::s_last_geometry_width = avi.geometry.base_width;
      LibretroHost::s_last_geometry_height = avi.geometry.base_height;
      LibretroHost::s_last_aspect_ratio = avi.geometry.aspect_ratio;
      LibretroHost::s_last_fps = avi.timing.fps;
      s_environment_callback(RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO, &avi);
    }
  }
}

void Host::SetDefaultSettings(SettingsInterface& si, bool ignore_user_prefs)
{
  si.SetStringValue("GPU", "Renderer", Settings::GetRendererName(GPURenderer::Software));
  si.SetBoolValue("GPU", "UseThread", false);
  si.SetStringValue("Audio", "Backend", AudioStream::GetBackendName(AudioBackend::Null));
  si.SetBoolValue("Main", "ApplyGameSettings", false);
  si.SetBoolValue("BIOS", "PatchFastBoot", false);
  si.SetFloatValue("Main", "EmulationSpeed", 0.0f);

  si.SetBoolValue("InputSources", "Keyboard", false);
  si.SetBoolValue("InputSources", "Pointer", false);
}

void Host::OnSettingsResetToDefault(bool host, bool system, bool controller)
{
}


void Host::OnSystemStarting()
{
}

static void NotifyCompatibilitySettings();
static void OnRunningGameChanged(const std::string& game_serial, const std::string& game_name)
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Game: %s (%s)\n", game_name.c_str(), game_serial.c_str());
  SkipEngine::OnGameChanged(game_serial, game_name);
  SkipTrainer::OnGameChanged(game_serial); // also persists the previous game's candidates
  LibretroHost::PushCoreOptions();         // rebuild the menu with this game's per-rule skip toggles
  NotifyCompatibilitySettings();
}

void Host::OnSystemStarted(const std::string& disc_path, const std::string& game_serial, const std::string& game_name,
                           GameHash game_hash)
{
  OnRunningGameChanged(game_serial, game_name);
}

void Host::OnSystemStopping()
{
  LibretroHost::s_hw_render_enabled = false;
  LibretroHost::s_hw_context_valid = false;
  LibretroHost::s_av_info_live = false;
}

void Host::OnSystemDestroyed()
{
  OnRunningGameChanged({}, {});
}

void Host::OnSystemPaused()
{
}

void Host::OnSystemResumed()
{
}

void Host::OnSystemAbnormalShutdown(const std::string_view reason)
{
  LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Abnormal shutdown: %.*s\n",
              static_cast<int>(reason.size()), reason.data());
}

void Host::OnPerformanceCountersUpdated(const GPUBackend* gpu_backend)
{
}

static void NotifyCompatibilitySettings()
{
  const GameDatabase::Entry* entry = System::GetGameDatabaseEntry();
  if (!entry || !g_settings.apply_compatibility_settings)
    return;

  std::string lines;

  for (u32 i = 0; i < static_cast<u32>(GameDatabase::Trait::MaxCount); i++)
  {
    if (entry->HasTrait(static_cast<GameDatabase::Trait>(i)))
    {
      if (!lines.empty())
        lines += '\n';
      lines += GameDatabase::GetTraitDisplayName(static_cast<GameDatabase::Trait>(i));
    }
  }

  if (entry->dma_max_slice_ticks.has_value(entry->override_mask) || entry->dma_halt_ticks.has_value(entry->override_mask))
  {
    if (!lines.empty())
      lines += '\n';
    lines += "DMA timing adjustment";
  }

  if (entry->display_active_start_offset.has_value(entry->override_mask) || entry->display_active_end_offset.has_value(entry->override_mask) ||
      entry->display_line_start_offset.has_value(entry->override_mask) || entry->display_line_end_offset.has_value(entry->override_mask))
  {
    if (!lines.empty())
      lines += '\n';
    lines += "Display offset adjustment";
  }

  if (entry->gpu_pgxp_tolerance.has_value(entry->override_mask) || entry->gpu_pgxp_depth_threshold.has_value(entry->override_mask))
  {
    if (!lines.empty())
      lines += '\n';
    lines += "PGXP tolerance adjustment";
  }

  if (entry->cpu_overclock.has_value(entry->override_mask))
  {
    if (!lines.empty())
      lines += '\n';
    lines += "CPU overclock adjustment";
  }

  u32 num_fallbacks = 0;
  const auto* fallbacks = GameDatabase::GetControllerFallbacks(num_fallbacks);
  for (u32 i = 0; i < num_fallbacks; i++)
  {
    if (!lines.empty())
      lines += '\n';
    lines += fmt::format("Port {}: {} -> {}",
      fallbacks[i].port + 1,
      Controller::GetControllerInfo(fallbacks[i].original_type).GetDisplayName(),
      Controller::GetControllerInfo(fallbacks[i].fallback_type).GetDisplayName());
  }

  if (lines.empty())
    return;

  std::string msg = "Compatibility fixes applied:\n" + lines +
                    "\n\nDisable via Core Options > Apply Compatibility Settings";

  struct retro_message_ext msg_ext = {};
  msg_ext.msg = msg.c_str();
  msg_ext.duration = 8000;
  msg_ext.priority = 2;
  msg_ext.level = RETRO_LOG_INFO;
  msg_ext.target = RETRO_MESSAGE_TARGET_ALL;
  msg_ext.type = RETRO_MESSAGE_TYPE_NOTIFICATION;
  s_environment_callback(RETRO_ENVIRONMENT_SET_MESSAGE_EXT, &msg_ext);
}

void Host::OnSystemGameChanged(const std::string& disc_path, const std::string& game_serial,
                               const std::string& game_name, GameHash hash)
{
  OnRunningGameChanged(game_serial, game_name);
}

void Host::OnSystemUndoStateAvailabilityChanged(bool available, u64 timestamp)
{
}

void Host::PumpMessagesOnCoreThread()
{
  LibretroHost::ProcessCoreThreadEvents();

  LibretroHost::s_frame_done = true;
  System::PauseSystem(true);
  System::InterruptExecution();
}

void Host::RequestResizeHostDisplay(s32 width, s32 height)
{
}

void Host::RequestSystemShutdown(bool allow_confirm, bool save_state, bool check_memcard_busy)
{
  LibretroHost::s_shutdown_requested = true;
}


std::optional<WindowInfo> Host::AcquireRenderWindow(RenderAPI render_api, bool fullscreen, bool exclusive_fullscreen,
                                                    Error* error)
{
  if (LibretroHost::s_hw_render_enabled && LibretroHost::s_hw_context_valid &&
      (render_api == RenderAPI::OpenGL || render_api == RenderAPI::OpenGLES) && g_gpu_device)
  {
    auto libretro_context =
      std::make_unique<LibretroOpenGLContext>(LibretroHost::s_hw_render_callback.get_proc_address);
    static_cast<OpenGLDevice*>(g_gpu_device.get())->SetExternalContext(std::move(libretro_context));
  }

#ifdef ENABLE_VULKAN
  if (LibretroHost::s_using_vulkan_renderer && LibretroHost::s_hw_context_valid &&
      render_api == RenderAPI::Vulkan && g_gpu_device)
  {
    auto* vk_dev = static_cast<VulkanDevice*>(g_gpu_device.get());
    vk_dev->SetExternalDeviceHandles(LibretroHost::s_vulkan_physical_device, LibretroHost::s_vulkan_device,
                                     LibretroHost::s_vulkan_queue, LibretroHost::s_vulkan_queue_family_index);
    vk_dev->SetQueueLockCallbacks(
      [](){ LibretroHost::s_vulkan_render_interface->lock_queue(LibretroHost::s_vulkan_render_interface->handle); },
      [](){ LibretroHost::s_vulkan_render_interface->unlock_queue(LibretroHost::s_vulkan_render_interface->handle); });
  }
#endif

  return WindowInfo();
}

WindowInfoType Host::GetRenderWindowInfoType()
{
  return WindowInfoType::Surfaceless;
}

void Host::ReleaseRenderWindow()
{
}

bool Host::CanChangeFullscreenMode(bool new_fullscreen_state)
{
  return false;
}


void Host::ReportDebuggerEvent(CPU::DebuggerEvent event, std::string_view message)
{
  LibretroLog(RETRO_LOG_WARN, "[GooseStation] Debug: %.*s\n",
              static_cast<int>(message.size()), message.data());
}


void LibretroHost::ProcessCoreThreadEvents()
{
  std::unique_lock lock(s_core_events_mutex);
  for (;;)
  {
    if (s_core_events.empty())
      break;

    auto event = std::move(s_core_events.front());
    s_core_events.pop_front();
    lock.unlock();
    event.first();
    lock.lock();

    if (event.second)
    {
      s_blocking_events_pending--;
      s_core_events_done.notify_one();
    }
  }
}


bool LibretroHost::InitializeFoldersAndConfig(Error* error)
{
  EmuFolders::AppRoot = s_system_directory;
  EmuFolders::DataRoot = Path::Combine(s_system_directory, "goosestation");

  const std::string resources_subpath = Path::Combine(s_system_directory, "duckstation/resources");
  const std::string resources_altpath = Path::Combine(s_system_directory, "duckstation");
  if (FileSystem::DirectoryExists(resources_subpath.c_str()))
    EmuFolders::Resources = resources_subpath;
  else if (FileSystem::DirectoryExists(resources_altpath.c_str()))
    EmuFolders::Resources = resources_altpath;
  else
    EmuFolders::Resources = Path::Combine(s_system_directory, "goosestation/resources");

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Resources: %s (%s)\n", EmuFolders::Resources.c_str(),
              FileSystem::DirectoryExists(EmuFolders::Resources.c_str()) ? "found" : "not found, non-fatal");

  if (!Core::InitializeBaseSettingsLayer({}, error))
    return false;

  Log::SetConsoleOutputParams(false, false);

  const auto lock = Core::GetSettingsLock();
  SettingsInterface& si = *Core::GetBaseSettingsLayer();
  si.SetStringValue("GPU", "Renderer", Settings::GetRendererName(GPURenderer::Software));
  si.SetBoolValue("GPU", "UseThread", false);
  si.SetBoolValue("GPU", "DisableShaderCache", false);
  si.SetStringValue("Audio", "Backend", AudioStream::GetBackendName(AudioBackend::Null));
  si.SetStringValue("Pad1", "Type", Controller::GetControllerInfo(ControllerType::AnalogController).name);
  si.SetStringValue("Pad2", "Type", Controller::GetControllerInfo(ControllerType::None).name);
  si.SetStringValue("MemoryCards", "Card1Type", Settings::GetMemoryCardTypeName(MemoryCardType::Shared));
  si.SetStringValue("MemoryCards", "Card2Type", Settings::GetMemoryCardTypeName(MemoryCardType::None));
  si.SetStringValue("ControllerPorts", "MultitapMode", Settings::GetMultitapModeName(MultitapMode::Disabled));
  si.SetBoolValue("Logging", "LogToConsole", false);
  si.SetBoolValue("Logging", "LogToFile", false);
  si.SetStringValue("Logging", "LogLevel", Settings::GetLogLevelName(Log::Level::Dev));
  si.SetBoolValue("Main", "ApplyGameSettings", false);
  si.SetBoolValue("BIOS", "PatchFastBoot", false);
  si.SetFloatValue("Main", "EmulationSpeed", 0.0f);

  si.SetStringValue("BIOS", "SearchDirectory", s_system_directory.c_str());

  si.SetBoolValue("InputSources", "Keyboard", false);
  si.SetBoolValue("InputSources", "Pointer", false);

  if (!s_save_directory.empty())
    si.SetStringValue("MemoryCards", "Directory", s_save_directory.c_str());

  EmuFolders::LoadConfig(si);

  FileSystem::EnsureDirectoryExists(EmuFolders::Cache.c_str(), false);

  return true;
}

void LibretroHost::SetControllerInfo()
{
  if (!s_environment_callback)
    return;

  static const retro_controller_description s_controllers[] = {
    {"RetroPad (see Core Options > Input)", RETRO_DEVICE_JOYPAD},
    {"None", RETRO_DEVICE_NONE},
  };

  static retro_controller_info s_controller_info[NUM_CONTROLLER_AND_CARD_PORTS + 1];
  for (u32 i = 0; i < NUM_CONTROLLER_AND_CARD_PORTS; i++)
  {
    s_controller_info[i].types = s_controllers;
    s_controller_info[i].num_types = sizeof(s_controllers) / sizeof(s_controllers[0]);
  }
  s_controller_info[NUM_CONTROLLER_AND_CARD_PORTS].types = nullptr;
  s_controller_info[NUM_CONTROLLER_AND_CARD_PORTS].num_types = 0;

  s_environment_callback(RETRO_ENVIRONMENT_SET_CONTROLLER_INFO, s_controller_info);
}

static std::vector<retro_input_descriptor> s_input_descriptors_storage;

void LibretroHost::SetInputDescriptors()
{
  if (!s_environment_callback)
    return;

  std::array<std::string, NUM_CONTROLLER_AND_CARD_PORTS> pad_types;
  {
    auto lock = Core::GetSettingsLock();
    SettingsInterface& si = *Core::GetBaseSettingsLayer();
    for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
    {
      const TinyString section = TinyString::from_format("Pad{}", port + 1);
      pad_types[port] = si.GetStringValue(section, "Type", "None");
    }
  }

  static const struct
  {
    unsigned id;
    const char* name;
  } digital_buttons[] = {
    {RETRO_DEVICE_ID_JOYPAD_UP, "D-Pad Up"},
    {RETRO_DEVICE_ID_JOYPAD_DOWN, "D-Pad Down"},
    {RETRO_DEVICE_ID_JOYPAD_LEFT, "D-Pad Left"},
    {RETRO_DEVICE_ID_JOYPAD_RIGHT, "D-Pad Right"},
    {RETRO_DEVICE_ID_JOYPAD_B, "Cross"},
    {RETRO_DEVICE_ID_JOYPAD_A, "Circle"},
    {RETRO_DEVICE_ID_JOYPAD_Y, "Square"},
    {RETRO_DEVICE_ID_JOYPAD_X, "Triangle"},
    {RETRO_DEVICE_ID_JOYPAD_L, "L1"},
    {RETRO_DEVICE_ID_JOYPAD_R, "R1"},
    {RETRO_DEVICE_ID_JOYPAD_L2, "L2"},
    {RETRO_DEVICE_ID_JOYPAD_R2, "R2"},
    {RETRO_DEVICE_ID_JOYPAD_SELECT, "Select"},
    {RETRO_DEVICE_ID_JOYPAD_START, "Start"},
  };

  s_input_descriptors_storage.clear();

  for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
  {
    const std::string& type = pad_types[port];
    if (type == "None" || type.empty())
      continue;

    const bool negcon = (type == "NeGcon" || type == "NeGconRumble");
    if (negcon)
    {
      static const struct { unsigned id; const char* name; } negcon_descriptors[] = {
        {RETRO_DEVICE_ID_JOYPAD_UP, "D-Pad Up"}, {RETRO_DEVICE_ID_JOYPAD_DOWN, "D-Pad Down"},
        {RETRO_DEVICE_ID_JOYPAD_LEFT, "D-Pad Left"}, {RETRO_DEVICE_ID_JOYPAD_RIGHT, "D-Pad Right"},
        {RETRO_DEVICE_ID_JOYPAD_A, "A"}, {RETRO_DEVICE_ID_JOYPAD_X, "B"},
        {RETRO_DEVICE_ID_JOYPAD_START, "Start"}, {RETRO_DEVICE_ID_JOYPAD_R, "R"},
        {RETRO_DEVICE_ID_JOYPAD_R2, "I (Analog)"}, {RETRO_DEVICE_ID_JOYPAD_L2, "II (Analog)"},
        {RETRO_DEVICE_ID_JOYPAD_L, "L (Analog)"},
      };
      for (const auto& b : negcon_descriptors)
        s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, b.id, b.name});
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, "Steering"});
      continue;
    }

    if (type == "GunCon")
    {
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_TRIGGER, "Trigger"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_AUX_A, "A (Lightgun)"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_AUX_B, "B (Lightgun)"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_RELOAD, "Shoot Offscreen"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A, "GunCon A"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B, "GunCon B"});
      continue;
    }

    if (type == "Justifier")
    {
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_TRIGGER, "Trigger"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_START, "Start (Lightgun)"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_SELECT, "Back (Lightgun)"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_RELOAD, "Shoot Offscreen"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START, "Justifier Start"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_SELECT, "Justifier Back"});
      continue;
    }

    if (type == "PlayStationMouse")
    {
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_LEFT, "Left Button"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_RIGHT, "Right Button"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A, "Left Button (Touch)"});
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B, "Right Button (Touch)"});
      continue;
    }

    if (type == "DDGoController")
    {
      static const struct { unsigned id; const char* name; } ddgo_descriptors[] = {
        {RETRO_DEVICE_ID_JOYPAD_A, "A"}, {RETRO_DEVICE_ID_JOYPAD_B, "B"}, {RETRO_DEVICE_ID_JOYPAD_X, "C"},
        {RETRO_DEVICE_ID_JOYPAD_SELECT, "Select"}, {RETRO_DEVICE_ID_JOYPAD_START, "Start"},
        {RETRO_DEVICE_ID_JOYPAD_R2, "Power (Analog)"}, {RETRO_DEVICE_ID_JOYPAD_L2, "Brake (Analog)"},
      };
      for (const auto& b : ddgo_descriptors)
        s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, b.id, b.name});
      continue;
    }

    for (const auto& b : digital_buttons)
      s_input_descriptors_storage.push_back({port, RETRO_DEVICE_JOYPAD, 0, b.id, b.name});

    const bool analog = (type == "AnalogController" || type == "AnalogJoystick");
    if (analog)
    {
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L3, "L3 (Left Stick Click)"});
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_R3, "R3 (Right Stick Click)"});
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, "Left Analog X"});
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y, "Left Analog Y"});
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X, "Right Analog X"});
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y, "Right Analog Y"});
    }

    if (type == "JogCon")
    {
      s_input_descriptors_storage.push_back(
        {port, RETRO_DEVICE_ANALOG, RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, "Jog Dial"});
    }
  }

  s_input_descriptors_storage.push_back({0, 0, 0, 0, nullptr});
  s_environment_callback(RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS, s_input_descriptors_storage.data());
}

void LibretroHost::UpdateControllers()
{
  if (!s_input_poll_callback)
    return;

  s_input_poll_callback();

  for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
  {
    Controller* controller = System::GetController(port);
    if (!controller)
      continue;

    const ControllerType type = controller->GetType();

    if (type == ControllerType::NeGcon || type == ControllerType::NeGconRumble)
    {
      static constexpr std::array<std::pair<u32, u32>, 8> s_negcon_button_mapping = {{
        {static_cast<u32>(NeGcon::Button::Up), RETRO_DEVICE_ID_JOYPAD_UP},
        {static_cast<u32>(NeGcon::Button::Down), RETRO_DEVICE_ID_JOYPAD_DOWN},
        {static_cast<u32>(NeGcon::Button::Left), RETRO_DEVICE_ID_JOYPAD_LEFT},
        {static_cast<u32>(NeGcon::Button::Right), RETRO_DEVICE_ID_JOYPAD_RIGHT},
        {static_cast<u32>(NeGcon::Button::A), RETRO_DEVICE_ID_JOYPAD_A},
        {static_cast<u32>(NeGcon::Button::B), RETRO_DEVICE_ID_JOYPAD_X},
        {static_cast<u32>(NeGcon::Button::Start), RETRO_DEVICE_ID_JOYPAD_START},
        {static_cast<u32>(NeGcon::Button::R), RETRO_DEVICE_ID_JOYPAD_R},
      }};

      if (s_supports_input_bitmasks)
      {
        const u16 active =
          static_cast<u16>(s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_MASK));
        for (const auto& [bind_index, retro_id] : s_negcon_button_mapping)
          controller->SetBindState(bind_index, (active & (1u << retro_id)) ? 1.0f : 0.0f);
      }
      else
      {
        for (const auto& [bind_index, retro_id] : s_negcon_button_mapping)
          controller->SetBindState(bind_index, s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, retro_id) != 0 ? 1.0f : 0.0f);
      }

      const u32 half_axis_base = (type == ControllerType::NeGcon)
        ? static_cast<u32>(NeGcon::Button::Count)
        : static_cast<u32>(NeGconRumble::Button::Count);

      {
        const int16_t lx = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                                   RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X);
        controller->SetBindState(half_axis_base + static_cast<u32>(NeGcon::HalfAxis::SteeringLeft),
                                 (lx < 0) ? (static_cast<float>(-lx) / 32768.0f) : 0.0f);
        controller->SetBindState(half_axis_base + static_cast<u32>(NeGcon::HalfAxis::SteeringRight),
                                 (lx > 0) ? (static_cast<float>(lx) / 32767.0f) : 0.0f);
      }

      {
        int16_t val = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                             RETRO_DEVICE_INDEX_ANALOG_BUTTON, RETRO_DEVICE_ID_JOYPAD_R2);
        if (val == 0)
          val = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_R2) ? 32767 : 0;
        controller->SetBindState(half_axis_base + static_cast<u32>(NeGcon::HalfAxis::I),
                                 static_cast<float>(val) / 32767.0f);
      }

      {
        int16_t val = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                             RETRO_DEVICE_INDEX_ANALOG_BUTTON, RETRO_DEVICE_ID_JOYPAD_L2);
        if (val == 0)
          val = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L2) ? 32767 : 0;
        controller->SetBindState(half_axis_base + static_cast<u32>(NeGcon::HalfAxis::II),
                                 static_cast<float>(val) / 32767.0f);
      }

      {
        int16_t val = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                             RETRO_DEVICE_INDEX_ANALOG_BUTTON, RETRO_DEVICE_ID_JOYPAD_L);
        if (val == 0)
          val = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L) ? 32767 : 0;
        controller->SetBindState(half_axis_base + static_cast<u32>(NeGcon::HalfAxis::L),
                                 static_cast<float>(val) / 32767.0f);
      }

      continue;
    }

    if (type == ControllerType::GunCon)
    {
      const bool jp_a = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A) != 0;
      const bool jp_b = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B) != 0;
      bool trigger = false, shoot_offscreen = false, btn_a = jp_a, btn_b = jp_b;
      auto apply_guncon = [&](LightgunMouseAction action) {
        switch (action) {
          case LightgunMouseAction::Trigger: trigger = true; break;
          case LightgunMouseAction::ShootOffscreen: shoot_offscreen = true; break;
          case LightgunMouseAction::A: btn_a = true; break;
          case LightgunMouseAction::B: btn_b = true; break;
          default: break;
        }
      };
      for (u8 src = 0; src < MCS_COUNT; src++)
        if (ReadMouseClickSource(port, src))
          apply_guncon(s_guncon_click[src]);

      controller->SetBindState(static_cast<u32>(GunCon::Binding::Trigger), (trigger || shoot_offscreen) ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(GunCon::Binding::A), btn_a ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(GunCon::Binding::B), btn_b ? 1.0f : 0.0f);

      const int16_t gun_x = s_input_state_callback(port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_SCREEN_X);
      const int16_t gun_y = s_input_state_callback(port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_SCREEN_Y);
      const bool offscreen = s_input_state_callback(port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_IS_OFFSCREEN) != 0;

      const float norm_x = (static_cast<float>(gun_x) / 32767.0f + 1.0f) * 0.5f;
      const float norm_y = (static_cast<float>(gun_y) / 32767.0f + 1.0f) * 0.5f;
      static_cast<GunCon*>(controller)->SetNormalizedPosition(norm_x, norm_y, offscreen || shoot_offscreen);

      continue;
    }

    if (type == ControllerType::Justifier)
    {
      const bool jp_start = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START) != 0;
      const bool jp_back = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_SELECT) != 0;

      bool trigger = false, shoot_offscreen = false, start = jp_start, back = jp_back;
      auto apply_justifier = [&](LightgunMouseAction action) {
        switch (action) {
          case LightgunMouseAction::Trigger: trigger = true; break;
          case LightgunMouseAction::ShootOffscreen: shoot_offscreen = true; break;
          case LightgunMouseAction::Start: start = true; break;
          case LightgunMouseAction::Back: back = true; break;
          default: break;
        }
      };
      for (u8 src = 0; src < MCS_COUNT; src++)
        if (ReadMouseClickSource(port, src))
          apply_justifier(s_justifier_click[src]);

      controller->SetBindState(static_cast<u32>(Justifier::Binding::Trigger), (trigger || shoot_offscreen) ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(Justifier::Binding::Start), start ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(Justifier::Binding::Back), back ? 1.0f : 0.0f);

      const int16_t gun_x = s_input_state_callback(port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_SCREEN_X);
      const int16_t gun_y = s_input_state_callback(port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_SCREEN_Y);
      const bool offscreen = s_input_state_callback(port, RETRO_DEVICE_LIGHTGUN, 0, RETRO_DEVICE_ID_LIGHTGUN_IS_OFFSCREEN) != 0;

      const float norm_x = (static_cast<float>(gun_x) / 32767.0f + 1.0f) * 0.5f;
      const float norm_y = (static_cast<float>(gun_y) / 32767.0f + 1.0f) * 0.5f;
      static_cast<Justifier*>(controller)->SetNormalizedPosition(norm_x, norm_y, offscreen || shoot_offscreen);

      continue;
    }

    if (type == ControllerType::PlayStationMouse)
    {
      bool left = s_input_state_callback(port, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_LEFT) != 0;
      bool right = s_input_state_callback(port, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_RIGHT) != 0;
      int16_t dx = s_input_state_callback(port, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_X);
      int16_t dy = s_input_state_callback(port, RETRO_DEVICE_MOUSE, 0, RETRO_DEVICE_ID_MOUSE_Y);

      if (dx == 0 && dy == 0 && !left && !right)
      {
        const bool pressed = s_input_state_callback(port, RETRO_DEVICE_POINTER, 0, RETRO_DEVICE_ID_POINTER_PRESSED) != 0;
        if (pressed)
        {
          const int16_t px = s_input_state_callback(port, RETRO_DEVICE_POINTER, 0, RETRO_DEVICE_ID_POINTER_X);
          const int16_t py = s_input_state_callback(port, RETRO_DEVICE_POINTER, 0, RETRO_DEVICE_ID_POINTER_Y);
          if (s_mouse_pointer_active[port])
          {
            dx = static_cast<int16_t>((px - s_mouse_pointer_x[port]) / 128);
            dy = static_cast<int16_t>((py - s_mouse_pointer_y[port]) / 128);
          }
          s_mouse_pointer_x[port] = px;
          s_mouse_pointer_y[port] = py;
        }
        s_mouse_pointer_active[port] = pressed;
        left = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A) != 0;
        right = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B) != 0;
      }

      controller->SetBindState(static_cast<u32>(PlayStationMouse::Binding::Left), left ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(PlayStationMouse::Binding::Right), right ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(PlayStationMouse::Binding::PointerX), static_cast<float>(dx));
      controller->SetBindState(static_cast<u32>(PlayStationMouse::Binding::PointerY), static_cast<float>(dy));

      continue;
    }

    if (type == ControllerType::DDGoController)
    {
      static constexpr std::array<std::pair<u32, u32>, 5> s_ddgo_button_mapping = {{
        {static_cast<u32>(DDGoController::Bind::A), RETRO_DEVICE_ID_JOYPAD_A},
        {static_cast<u32>(DDGoController::Bind::B), RETRO_DEVICE_ID_JOYPAD_B},
        {static_cast<u32>(DDGoController::Bind::C), RETRO_DEVICE_ID_JOYPAD_X},
        {static_cast<u32>(DDGoController::Bind::Select), RETRO_DEVICE_ID_JOYPAD_SELECT},
        {static_cast<u32>(DDGoController::Bind::Start), RETRO_DEVICE_ID_JOYPAD_START},
      }};

      for (const auto& [bind_index, retro_id] : s_ddgo_button_mapping)
        controller->SetBindState(bind_index, s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, retro_id) != 0 ? 1.0f : 0.0f);

      {
        int16_t val = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                             RETRO_DEVICE_INDEX_ANALOG_BUTTON, RETRO_DEVICE_ID_JOYPAD_R2);
        if (val == 0)
          val = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_R2) ? 32767 : 0;
        controller->SetBindState(static_cast<u32>(DDGoController::Bind::Power),
                                 static_cast<float>(val) / 32767.0f);
      }

      {
        int16_t val = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                             RETRO_DEVICE_INDEX_ANALOG_BUTTON, RETRO_DEVICE_ID_JOYPAD_L2);
        if (val == 0)
          val = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L2) ? 32767 : 0;
        controller->SetBindState(static_cast<u32>(DDGoController::Bind::Brake),
                                 static_cast<float>(val) / 32767.0f);
      }

      continue;
    }

    static constexpr std::array<std::pair<u32, u32>, 14> s_button_mapping = {{
      {static_cast<u32>(DigitalController::Button::Up), RETRO_DEVICE_ID_JOYPAD_UP},
      {static_cast<u32>(DigitalController::Button::Down), RETRO_DEVICE_ID_JOYPAD_DOWN},
      {static_cast<u32>(DigitalController::Button::Left), RETRO_DEVICE_ID_JOYPAD_LEFT},
      {static_cast<u32>(DigitalController::Button::Right), RETRO_DEVICE_ID_JOYPAD_RIGHT},
      {static_cast<u32>(DigitalController::Button::Cross), RETRO_DEVICE_ID_JOYPAD_B},
      {static_cast<u32>(DigitalController::Button::Circle), RETRO_DEVICE_ID_JOYPAD_A},
      {static_cast<u32>(DigitalController::Button::Square), RETRO_DEVICE_ID_JOYPAD_Y},
      {static_cast<u32>(DigitalController::Button::Triangle), RETRO_DEVICE_ID_JOYPAD_X},
      {static_cast<u32>(DigitalController::Button::L1), RETRO_DEVICE_ID_JOYPAD_L},
      {static_cast<u32>(DigitalController::Button::R1), RETRO_DEVICE_ID_JOYPAD_R},
      {static_cast<u32>(DigitalController::Button::L2), RETRO_DEVICE_ID_JOYPAD_L2},
      {static_cast<u32>(DigitalController::Button::R2), RETRO_DEVICE_ID_JOYPAD_R2},
      {static_cast<u32>(DigitalController::Button::Select), RETRO_DEVICE_ID_JOYPAD_SELECT},
      {static_cast<u32>(DigitalController::Button::Start), RETRO_DEVICE_ID_JOYPAD_START},
    }};

    if (s_supports_input_bitmasks)
    {
      const u16 active =
        static_cast<u16>(s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_MASK));
      for (const auto& [bind_index, retro_id] : s_button_mapping)
        controller->SetBindState(bind_index, (active & (1u << retro_id)) ? 1.0f : 0.0f);
    }
    else
    {
      for (const auto& [bind_index, retro_id] : s_button_mapping)
      {
        const int16_t state = s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, retro_id);
        controller->SetBindState(bind_index, state != 0 ? 1.0f : 0.0f);
      }
    }

    if (type == ControllerType::AnalogController || type == ControllerType::AnalogJoystick)
    {
      controller->SetBindState(static_cast<u32>(AnalogController::Button::L3),
                               s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_L3) != 0 ? 1.0f : 0.0f);
      controller->SetBindState(static_cast<u32>(AnalogController::Button::R3),
                               s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_R3) != 0 ? 1.0f : 0.0f);

      static constexpr u32 HALF_AXIS_BASE = static_cast<u32>(AnalogController::Button::Count);

      {
        const int16_t lx = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                                   RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X);
        const float neg = (lx < 0) ? (static_cast<float>(-lx) / 32768.0f) : 0.0f;
        const float pos = (lx > 0) ? (static_cast<float>(lx) / 32767.0f) : 0.0f;
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::LLeft), neg);
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::LRight), pos);
      }

      {
        const int16_t ly = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                                   RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y);
        const float neg = (ly < 0) ? (static_cast<float>(-ly) / 32768.0f) : 0.0f;
        const float pos = (ly > 0) ? (static_cast<float>(ly) / 32767.0f) : 0.0f;
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::LUp), neg);
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::LDown), pos);
      }

      {
        const int16_t rx = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                                   RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X);
        const float neg = (rx < 0) ? (static_cast<float>(-rx) / 32768.0f) : 0.0f;
        const float pos = (rx > 0) ? (static_cast<float>(rx) / 32767.0f) : 0.0f;
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::RLeft), neg);
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::RRight), pos);
      }

      {
        const int16_t ry = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                                   RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y);
        const float neg = (ry < 0) ? (static_cast<float>(-ry) / 32768.0f) : 0.0f;
        const float pos = (ry > 0) ? (static_cast<float>(ry) / 32767.0f) : 0.0f;
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::RUp), neg);
        controller->SetBindState(HALF_AXIS_BASE + static_cast<u32>(AnalogController::HalfAxis::RDown), pos);
      }
    }

    if (s_analog_toggle_combo > 0 && type == ControllerType::AnalogController)
    {
      const auto poll = [port](u32 id) {
        return s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, id) != 0;
      };

      if (!s_analog_combo_active[port])
      {
        bool match = false;
        switch (s_analog_toggle_combo)
        {
          case 1: match = poll(RETRO_DEVICE_ID_JOYPAD_L) && poll(RETRO_DEVICE_ID_JOYPAD_R) && poll(RETRO_DEVICE_ID_JOYPAD_SELECT); break;
          case 2: match = poll(RETRO_DEVICE_ID_JOYPAD_L) && poll(RETRO_DEVICE_ID_JOYPAD_R) && poll(RETRO_DEVICE_ID_JOYPAD_START); break;
          case 3: match = poll(RETRO_DEVICE_ID_JOYPAD_L) && poll(RETRO_DEVICE_ID_JOYPAD_R) && poll(RETRO_DEVICE_ID_JOYPAD_L3); break;
          case 4: match = poll(RETRO_DEVICE_ID_JOYPAD_L) && poll(RETRO_DEVICE_ID_JOYPAD_R) && poll(RETRO_DEVICE_ID_JOYPAD_R3); break;
          case 5: match = poll(RETRO_DEVICE_ID_JOYPAD_L2) && poll(RETRO_DEVICE_ID_JOYPAD_R2) && poll(RETRO_DEVICE_ID_JOYPAD_SELECT); break;
          case 6: match = poll(RETRO_DEVICE_ID_JOYPAD_L2) && poll(RETRO_DEVICE_ID_JOYPAD_R2) && poll(RETRO_DEVICE_ID_JOYPAD_START); break;
          case 7: match = poll(RETRO_DEVICE_ID_JOYPAD_L2) && poll(RETRO_DEVICE_ID_JOYPAD_R2) && poll(RETRO_DEVICE_ID_JOYPAD_L3); break;
          case 8: match = poll(RETRO_DEVICE_ID_JOYPAD_L2) && poll(RETRO_DEVICE_ID_JOYPAD_R2) && poll(RETRO_DEVICE_ID_JOYPAD_R3); break;
          case 9: match = poll(RETRO_DEVICE_ID_JOYPAD_L3) && poll(RETRO_DEVICE_ID_JOYPAD_R3); break;
        }

        if (match)
        {
          s_analog_combo_active[port] = true;
          auto* analog = static_cast<AnalogController*>(controller);
          const bool was_on = analog->IsAnalogModeEnabled();
          analog->ToggleAnalogMode(); // flips digital/analog now, respecting any game-imposed lock
          const bool now_on = analog->IsAnalogModeEnabled();
          if (now_on != was_on)
          {
            char buf[48];
            std::snprintf(buf, sizeof(buf), "DualShock analog: %s", now_on ? "ON" : "OFF");
            Trainer::ShowMessage(buf);
          }
        }
      }
      else
      {
        if (!poll(RETRO_DEVICE_ID_JOYPAD_L) && !poll(RETRO_DEVICE_ID_JOYPAD_R) &&
            !poll(RETRO_DEVICE_ID_JOYPAD_L2) && !poll(RETRO_DEVICE_ID_JOYPAD_R2) &&
            !poll(RETRO_DEVICE_ID_JOYPAD_L3) && !poll(RETRO_DEVICE_ID_JOYPAD_R3) &&
            !poll(RETRO_DEVICE_ID_JOYPAD_START) && !poll(RETRO_DEVICE_ID_JOYPAD_SELECT))
        {
          s_analog_combo_active[port] = false;
        }
      }
    }

    if (type == ControllerType::JogCon)
    {
      static constexpr u32 JOGCON_HALF_AXIS_BASE = static_cast<u32>(JogCon::Button::MaxCount);
      const int16_t lx = s_input_state_callback(port, RETRO_DEVICE_ANALOG,
                                                 RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X);
      controller->SetBindState(JOGCON_HALF_AXIS_BASE + static_cast<u32>(JogCon::HalfAxis::SteeringLeft),
                               (lx < 0) ? (static_cast<float>(-lx) / 32768.0f) : 0.0f);
      controller->SetBindState(JOGCON_HALF_AXIS_BASE + static_cast<u32>(JogCon::HalfAxis::SteeringRight),
                               (lx > 0) ? (static_cast<float>(lx) / 32767.0f) : 0.0f);
    }
  }

}

void LibretroHost::PushCoreOptions()
{
  if (!s_environment_callback || !s_static_option_defs)
    return;

  const u32 rule_count = SkipEngine::ActiveRuleCount();

  std::string serial_token = System::GetGameSerial();
  for (char& c : serial_token)
  {
    const bool keep = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9');
    if (!keep)
      c = '_';
  }

  s_rule_option_keys.clear();
  s_rule_option_labels.clear();
  s_rule_option_keys.reserve(rule_count);
  s_rule_option_labels.reserve(rule_count);
  for (u32 i = 0; i < rule_count; i++)
  {
    s_rule_option_keys.push_back("goosestation_skip_rule_" + serial_token + "_" + std::to_string(i));
    const std::string name = SkipEngine::ActiveRuleNameAt(i);
    s_rule_option_labels.push_back(name.empty() ? ("Skip Rule " + std::to_string(i + 1))
                                                : ("Rule: " + name));
  }

  s_dynamic_option_defs.clear();
  for (const retro_core_option_v2_definition* d = s_static_option_defs; d->key; ++d)
    s_dynamic_option_defs.push_back(*d);

  for (u32 i = 0; i < rule_count; i++)
  {
    retro_core_option_v2_definition def = {};
    def.key = s_rule_option_keys[i].c_str();
    def.desc = s_rule_option_labels[i].c_str();
    def.desc_categorized = s_rule_option_labels[i].c_str();
    def.info = "Enable or disable this individual skip rule for the running game.";
    def.category_key = "skip";
    def.values[0] = {"true", "Enabled"};
    def.values[1] = {"false", "Disabled"};
    def.values[2] = {nullptr, nullptr};
    def.default_value = "true";
    s_dynamic_option_defs.push_back(def);
  }

  s_dynamic_option_defs.push_back({nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, {{nullptr, nullptr}}, nullptr});

  s_dynamic_core_options.categories = s_static_option_cats;
  s_dynamic_core_options.definitions = s_dynamic_option_defs.data();
  s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_V2, &s_dynamic_core_options);
}

void LibretroHost::UpdateVariables(bool force)
{
  if (!force)
  {
    bool updated = false;
    if (s_environment_callback(RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE, &updated) && !updated)
      return;
  }

  auto lock = Core::GetSettingsLock();
  SettingsInterface& si = *Core::GetBaseSettingsLayer();
  const char* value;


  if (GetVariable("goosestation_region", &value))
    si.SetStringValue("Console", "Region", value);

  if (GetVariable("goosestation_bios_path_ntsc_j", &value))
    si.SetStringValue("BIOS", "PathNTSCJ", std::strcmp(value, "auto") != 0 ? value : "");
  if (GetVariable("goosestation_bios_path_ntsc_u", &value))
    si.SetStringValue("BIOS", "PathNTSCU", std::strcmp(value, "auto") != 0 ? value : "");
  if (GetVariable("goosestation_bios_path_pal", &value))
    si.SetStringValue("BIOS", "PathPAL", std::strcmp(value, "auto") != 0 ? value : "");

  if (GetVariable("goosestation_bios_fast_boot", &value))
    si.SetBoolValue("BIOS", "PatchFastBoot", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_bios_fast_forward_boot", &value))
    si.SetBoolValue("BIOS", "FastForwardBoot", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_bios_tty_logging", &value))
    si.SetBoolValue("BIOS", "TTYLogging", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cpu_execution_mode", &value))
    si.SetStringValue("CPU", "ExecutionMode", value);

  if (GetVariable("goosestation_cpu_overclock", &value))
  {
    const u32 percent = static_cast<u32>(std::atoi(value));
    if (percent != 100 && percent > 0)
    {
      si.SetBoolValue("CPU", "OverclockEnable", true);
      const u32 gcd_val = std::gcd(percent, 100u);
      si.SetUIntValue("CPU", "OverclockNumerator", percent / gcd_val);
      si.SetUIntValue("CPU", "OverclockDenominator", 100u / gcd_val);
    }
    else
    {
      si.SetBoolValue("CPU", "OverclockEnable", false);
      si.SetUIntValue("CPU", "OverclockNumerator", 1);
      si.SetUIntValue("CPU", "OverclockDenominator", 1);
    }
  }

  if (GetVariable("goosestation_cpu_recompiler_memory_exceptions", &value))
    si.SetBoolValue("CPU", "RecompilerMemoryExceptions", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cpu_recompiler_block_linking", &value))
    si.SetBoolValue("CPU", "RecompilerBlockLinking", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cpu_recompiler_icache", &value))
    si.SetBoolValue("CPU", "RecompilerICache", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cpu_fastmem_mode", &value))
    si.SetStringValue("CPU", "FastmemMode", value);

  if (GetVariable("goosestation_8mb_ram", &value))
    si.SetBoolValue("Console", "Enable8MBRAM", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_apply_compatibility_settings", &value))
    si.SetBoolValue("Main", "ApplyCompatibilitySettings", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_disable_all_enhancements", &value))
    si.SetBoolValue("Main", "DisableAllEnhancements", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_load_devices_from_save_states", &value))
    si.SetBoolValue("Main", "LoadDevicesFromSaveStates", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_internal_runahead", &value))
  {
    const u32 frames = (std::strcmp(value, "Disabled") == 0) ? 0u : static_cast<u32>(std::atoi(value));
    if (frames != LibretroHost::s_internal_runahead_frames)
    {
      LibretroHost::s_internal_runahead_frames = frames;
      LibretroHost::s_ir_ring_count = 0;
      LibretroHost::s_ir_ring_head = 0;
      LibretroHost::s_ir_have_digest = false;
    }
  }

  if (GetVariable("goosestation_internal_runahead_analog", &value))
    LibretroHost::s_internal_runahead_analog = (std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_skip_engine", &value))
    SkipEngine::SetEnabled(std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_skip_trainer_controller", &value))
    Trainer::SetPadHotkeys(std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_skip_cd_loads", &value))
    SkipEngine::SetSkipCdLoads(std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_skip_cd_load_niceness", &value))
    SkipEngine::SetCdLoadNiceness(static_cast<u32>(std::strtoul(value, nullptr, 10)));

  if (GetVariable("goosestation_skip_notifications", &value))
    SkipEngine::SetShowNotifications(std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_skip_memory_card", &value))
  {
    const bool on = (std::strcmp(value, "true") == 0);
    SkipEngine::SetSkipMemoryCard(on);
    si.SetBoolValue("MemoryCards", "FastForwardAccess", on);
  }

  for (u32 i = 0; i < s_rule_option_keys.size(); i++)
  {
    if (GetVariable(s_rule_option_keys[i].c_str(), &value))
      SkipEngine::SetRuleEnabledAt(i, std::strcmp(value, "true") == 0);
  }

  if (GetVariable("goosestation_renderer", &value))
  {
    if (s_boot_renderer.empty())
      s_boot_renderer = value;
    si.SetStringValue("GPU", "Renderer", s_boot_renderer.c_str());
  }

  if (GetVariable("goosestation_resolution_scale", &value))
  {
    u32 scale = static_cast<u32>(std::atoi(value));
    if (g_gpu_device && scale > 1)
    {
      const u32 max_scale = g_gpu_device->GetMaxTextureSize() / VRAM_WIDTH;
      if (scale > max_scale)
      {
        LibretroLog(RETRO_LOG_WARN,
                    "[GooseStation] Resolution scale %ux exceeds GPU max texture size (%u) — reset to %ux\n",
                    scale, g_gpu_device->GetMaxTextureSize(), max_scale);
        scale = max_scale;
        char buf[8];
        std::snprintf(buf, sizeof(buf), "%u", scale);
        retro_variable var = {"goosestation_resolution_scale", buf};
        s_environment_callback(RETRO_ENVIRONMENT_SET_VARIABLE, &var);
      }
    }
    si.SetUIntValue("GPU", "ResolutionScale", scale);
  }

  if (GetVariable("goosestation_gpu_multisamples", &value))
    si.SetUIntValue("GPU", "Multisamples", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_filter", &value))
    si.SetStringValue("GPU", "TextureFilter", value);

  if (GetVariable("goosestation_sprite_texture_filter", &value))
    si.SetStringValue("GPU", "SpriteTextureFilter", value);

  if (GetVariable("goosestation_dithering_mode", &value))
    si.SetStringValue("GPU", "DitheringMode", value);

  if (GetVariable("goosestation_deinterlacing", &value))
    si.SetStringValue("GPU", "DeinterlacingMode", value);

  if (GetVariable("goosestation_gpu_scaled_interlacing", &value))
    si.SetBoolValue("GPU", "ScaledInterlacing", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_line_detect_mode", &value))
    si.SetStringValue("GPU", "LineDetectMode", value);

  if (GetVariable("goosestation_gpu_downsample_mode", &value))
    si.SetStringValue("GPU", "DownsampleMode", value);

  if (GetVariable("goosestation_gpu_downsample_scale", &value))
    si.SetUIntValue("GPU", "DownsampleScale", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_gpu_wireframe_mode", &value))
    si.SetStringValue("GPU", "WireframeMode", value);

  if (GetVariable("goosestation_gpu_force_video_timing", &value))
    si.SetStringValue("GPU", "ForceVideoTiming", value);

  if (GetVariable("goosestation_chroma_smoothing", &value))
    si.SetBoolValue("GPU", "ChromaSmoothing24Bit", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_widescreen_hack", &value))
    si.SetBoolValue("GPU", "WidescreenHack", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_per_sample_shading", &value))
    si.SetBoolValue("GPU", "PerSampleShading", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_force_round_texcoords", &value))
    si.SetBoolValue("GPU", "ForceRoundTextureCoordinates", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_modulation_crop", &value))
    si.SetBoolValue("GPU", "EnableModulationCrop", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_texture_cache", &value))
    si.SetBoolValue("GPU", "EnableTextureCache", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_software_readbacks", &value))
    si.SetBoolValue("GPU", "UseSoftwareRendererForReadbacks", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_software_memory_states", &value))
    si.SetBoolValue("GPU", "UseSoftwareRendererForMemoryStates", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_enable", &value))
    si.SetBoolValue("GPU", "PGXPEnable", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_culling", &value))
    si.SetBoolValue("GPU", "PGXPCulling", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_texture_correction", &value))
    si.SetBoolValue("GPU", "PGXPTextureCorrection", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_color_correction", &value))
    si.SetBoolValue("GPU", "PGXPColorCorrection", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_depth_buffer", &value))
    si.SetBoolValue("GPU", "PGXPDepthBuffer", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_vertex_cache", &value))
    si.SetBoolValue("GPU", "PGXPVertexCache", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_cpu", &value))
    si.SetBoolValue("GPU", "PGXPCPU", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_preserve_proj_fp", &value))
    si.SetBoolValue("GPU", "PGXPPreserveProjFP", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_tolerance", &value))
    si.SetFloatValue("GPU", "PGXPTolerance", static_cast<float>(std::atof(value)));

  if (GetVariable("goosestation_pgxp_disable_2d", &value))
    si.SetBoolValue("GPU", "PGXPDisableOn2DPolygons", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_transparent_depth", &value))
    si.SetBoolValue("GPU", "PGXPTransparentDepthTest", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pgxp_depth_clear_threshold", &value))
    si.SetFloatValue("GPU", "PGXPDepthThreshold", static_cast<float>(std::atof(value)));

  if (GetVariable("goosestation_crop_mode", &value))
    si.SetStringValue("Display", "CropMode", value);

  if (GetVariable("goosestation_aspect_ratio", &value))
    si.SetStringValue("Display", "AspectRatio", value);

  if (GetVariable("goosestation_display_force_4_3_for_24bit", &value))
  {
    FMVMode mode = FMVMode::Off;
    if (std::strcmp(value, "zoom_16_9") == 0)
      mode = FMVMode::Zoom16_9;
    else if (std::strcmp(value, "true") == 0)
      mode = FMVMode::Fit4_3;
    LibretroHost::s_fmv_mode = mode;
    si.SetBoolValue("Display", "Force4_3For24Bit", mode != FMVMode::Off);
  }

  if (GetVariable("goosestation_display_rotation", &value))
    si.SetStringValue("Display", "Rotation", value);

  if (GetVariable("goosestation_display_active_start_offset", &value))
    si.SetIntValue("Display", "ActiveStartOffset", std::atoi(value));

  if (GetVariable("goosestation_display_active_end_offset", &value))
    si.SetIntValue("Display", "ActiveEndOffset", std::atoi(value));

  if (GetVariable("goosestation_display_line_start_offset", &value))
    si.SetIntValue("Display", "LineStartOffset", std::atoi(value));

  if (GetVariable("goosestation_display_line_end_offset", &value))
    si.SetIntValue("Display", "LineEndOffset", std::atoi(value));

  if (GetVariable("goosestation_display_internal_fps", &value))
  {
    using Mode = LibretroHost::InternalFPSDisplay;
    const Mode mode = (std::strcmp(value, "graph") == 0)      ? Mode::Graph :
                      (std::strcmp(value, "detailed") == 0)   ? Mode::Detailed :
                      (std::strcmp(value, "true") == 0)       ? Mode::Simple :
                                                                Mode::Off;
    if (mode != LibretroHost::s_internal_fps_display)
    {
      LibretroHost::s_internal_fps_display = mode;
      LibretroHost::s_internal_fps_graph_head = 0;
      LibretroHost::s_internal_fps_graph_columns = 0;
      LibretroHost::s_internal_fps_accumulator = 0.0f;
      LibretroHost::s_internal_fps_accumulated = 0;
    }
  }

  if (GetVariable("goosestation_audio_output_volume", &value))
    si.SetUIntValue("Audio", "OutputVolume", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_audio_fast_forward_volume", &value))
    si.SetUIntValue("Audio", "FastForwardVolume", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_audio_output_muted", &value))
    si.SetBoolValue("Audio", "OutputMuted", std::strcmp(value, "true") == 0);

  bool pad_type_changed = false;
  if (GetVariable("goosestation_controller_1_type", &value))
  {
    if (si.GetStringValue("Pad1", "Type") != std::string_view(value))
      pad_type_changed = true;
    si.SetStringValue("Pad1", "Type", value);
  }

  if (GetVariable("goosestation_controller_2_type", &value))
  {
    if (si.GetStringValue("Pad2", "Type") != std::string_view(value))
      pad_type_changed = true;
    si.SetStringValue("Pad2", "Type", value);
  }

  if (GetVariable("goosestation_multitap", &value))
    si.SetStringValue("ControllerPorts", "MultitapMode", value);

  if (GetVariable("goosestation_analog_toggle_combo", &value))
  {
    if (std::strcmp(value, "l1+r1+select") == 0) s_analog_toggle_combo = 1;
    else if (std::strcmp(value, "l1+r1+start") == 0) s_analog_toggle_combo = 2;
    else if (std::strcmp(value, "l1+r1+l3") == 0) s_analog_toggle_combo = 3;
    else if (std::strcmp(value, "l1+r1+r3") == 0) s_analog_toggle_combo = 4;
    else if (std::strcmp(value, "l2+r2+select") == 0) s_analog_toggle_combo = 5;
    else if (std::strcmp(value, "l2+r2+start") == 0) s_analog_toggle_combo = 6;
    else if (std::strcmp(value, "l2+r2+l3") == 0) s_analog_toggle_combo = 7;
    else if (std::strcmp(value, "l2+r2+r3") == 0) s_analog_toggle_combo = 8;
    else if (std::strcmp(value, "l3+r3") == 0) s_analog_toggle_combo = 9;
    else s_analog_toggle_combo = 0;
  }

  for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
  {
    const TinyString section = TinyString::from_format("Pad{}", port + 1);
    const std::string type = si.GetStringValue(section, "Type");

    if (type == "AnalogController")
    {
      if (GetVariable("goosestation_analog_force_on_reset", &value))
        si.SetBoolValue(section, "ForceAnalogOnReset", std::strcmp(value, "true") == 0);
      if (GetVariable("goosestation_analog_dpad_in_digital", &value))
        si.SetBoolValue(section, "AnalogDPadInDigitalMode", std::strcmp(value, "true") == 0);
      if (GetVariable("goosestation_analog_shoulder_buttons", &value))
        si.SetUIntValue(section, "AnalogShoulderButtons", static_cast<u32>(std::atoi(value)));
      if (GetVariable("goosestation_analog_trigger_buttons", &value))
        si.SetUIntValue(section, "AnalogTriggerButtons", static_cast<u32>(std::atoi(value)));
      if (GetVariable("goosestation_dualshock_deadzone", &value))
        si.SetFloatValue(section, "AnalogDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_dualshock_sensitivity", &value))
        si.SetFloatValue(section, "AnalogSensitivity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_dualshock_button_deadzone", &value))
        si.SetFloatValue(section, "ButtonDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_dualshock_invert_left", &value))
        si.SetUIntValue(section, "InvertLeftStick", static_cast<u32>(std::atoi(value)));
      if (GetVariable("goosestation_dualshock_invert_right", &value))
        si.SetUIntValue(section, "InvertRightStick", static_cast<u32>(std::atoi(value)));
      if (GetVariable("goosestation_dualshock_vibration_large", &value))
        si.SetIntValue(section, "LargeMotorVibrationBias", std::atoi(value));
      if (GetVariable("goosestation_dualshock_vibration_small", &value))
        si.SetIntValue(section, "SmallMotorVibrationBias", std::atoi(value));
    }
    else if (type == "AnalogJoystick")
    {
      if (GetVariable("goosestation_analogjoystick_deadzone", &value))
        si.SetFloatValue(section, "AnalogDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_analogjoystick_sensitivity", &value))
        si.SetFloatValue(section, "AnalogSensitivity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_analogjoystick_invert_left", &value))
        si.SetUIntValue(section, "InvertLeftStick", static_cast<u32>(std::atoi(value)));
      if (GetVariable("goosestation_analogjoystick_invert_right", &value))
        si.SetUIntValue(section, "InvertRightStick", static_cast<u32>(std::atoi(value)));
    }
    else if (type == "NeGcon")
    {
      if (GetVariable("goosestation_negcon_steering_deadzone", &value))
        si.SetFloatValue(section, "SteeringDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_steering_saturation", &value))
        si.SetFloatValue(section, "SteeringSaturation", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_steering_linearity", &value))
        si.SetFloatValue(section, "SteeringLinearity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_steering_scaling", &value))
        si.SetFloatValue(section, "SteeringScaling", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_i_deadzone", &value))
        si.SetFloatValue(section, "IDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_i_saturation", &value))
        si.SetFloatValue(section, "ISaturation", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_i_linearity", &value))
        si.SetFloatValue(section, "ILinearity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_i_scaling", &value))
        si.SetFloatValue(section, "IScaling", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_ii_deadzone", &value))
        si.SetFloatValue(section, "IIDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_ii_saturation", &value))
        si.SetFloatValue(section, "IISaturation", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_ii_linearity", &value))
        si.SetFloatValue(section, "IILinearity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_ii_scaling", &value))
        si.SetFloatValue(section, "IIScaling", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_l_deadzone", &value))
        si.SetFloatValue(section, "LDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_l_saturation", &value))
        si.SetFloatValue(section, "LSaturation", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_l_linearity", &value))
        si.SetFloatValue(section, "LLinearity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negcon_l_scaling", &value))
        si.SetFloatValue(section, "LScaling", static_cast<float>(std::atoi(value)) / 100.0f);
    }
    else if (type == "NeGconRumble")
    {
      if (GetVariable("goosestation_negconrumble_steering_deadzone", &value))
        si.SetFloatValue(section, "SteeringDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negconrumble_steering_sensitivity", &value))
        si.SetFloatValue(section, "SteeringSensitivity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_negconrumble_vibration_large", &value))
        si.SetIntValue(section, "LargeMotorVibrationBias", std::atoi(value));
      if (GetVariable("goosestation_negconrumble_vibration_small", &value))
        si.SetIntValue(section, "SmallMotorVibrationBias", std::atoi(value));
    }
    else if (type == "GunCon")
    {
      if (GetVariable("goosestation_guncon_x_scale", &value))
        si.SetFloatValue(section, "XScale", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_guncon_line_offset", &value))
        si.SetIntValue(section, "GunConLineOffset", std::atoi(value));
      if (GetVariable("goosestation_guncon_tick_offset", &value))
        si.SetIntValue(section, "GunConTickOffset", std::atoi(value));
      auto parse_guncon_action = [](const char* v, LightgunMouseAction fallback) -> LightgunMouseAction {
        if (std::strcmp(v, "Trigger") == 0) return LightgunMouseAction::Trigger;
        if (std::strcmp(v, "ShootOffscreen") == 0) return LightgunMouseAction::ShootOffscreen;
        if (std::strcmp(v, "A") == 0) return LightgunMouseAction::A;
        if (std::strcmp(v, "B") == 0) return LightgunMouseAction::B;
        if (std::strcmp(v, "None") == 0) return LightgunMouseAction::None;
        return fallback;
      };
      static const struct { const char* key; u8 src; } guncon_click_keys[] = {
        {"goosestation_guncon_left_click", MCS_LEFT},          {"goosestation_guncon_right_click", MCS_RIGHT},
        {"goosestation_guncon_middle_click", MCS_MIDDLE},      {"goosestation_guncon_button4_click", MCS_BUTTON4},
        {"goosestation_guncon_button5_click", MCS_BUTTON5},    {"goosestation_guncon_wheelup_click", MCS_WHEELUP},
        {"goosestation_guncon_wheeldown_click", MCS_WHEELDOWN},{"goosestation_guncon_hwheelup_click", MCS_HWHEELUP},
        {"goosestation_guncon_hwheeldown_click", MCS_HWHEELDOWN},
      };
      for (const auto& k : guncon_click_keys)
        if (GetVariable(k.key, &value))
          s_guncon_click[k.src] = parse_guncon_action(value, s_guncon_click[k.src]);
    }
    else if (type == "Justifier")
    {
      if (GetVariable("goosestation_justifier_x_scale", &value))
        si.SetFloatValue(section, "XScale", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_justifier_first_line", &value))
        si.SetIntValue(section, "FirstLineOffset", std::atoi(value));
      if (GetVariable("goosestation_justifier_last_line", &value))
        si.SetIntValue(section, "LastLineOffset", std::atoi(value));
      if (GetVariable("goosestation_justifier_tick_offset", &value))
        si.SetIntValue(section, "TickOffset", std::atoi(value));
      if (GetVariable("goosestation_justifier_oob_frames", &value))
        si.SetIntValue(section, "OffscreenOOBFrames", std::atoi(value));
      if (GetVariable("goosestation_justifier_trigger_frames", &value))
        si.SetIntValue(section, "OffscreenTriggerFrames", std::atoi(value));
      if (GetVariable("goosestation_justifier_release_frames", &value))
        si.SetIntValue(section, "OffscreenReleaseFrames", std::atoi(value));
      auto parse_justifier_action = [](const char* v, LightgunMouseAction fallback) -> LightgunMouseAction {
        if (std::strcmp(v, "Trigger") == 0) return LightgunMouseAction::Trigger;
        if (std::strcmp(v, "ShootOffscreen") == 0) return LightgunMouseAction::ShootOffscreen;
        if (std::strcmp(v, "Start") == 0) return LightgunMouseAction::Start;
        if (std::strcmp(v, "Back") == 0) return LightgunMouseAction::Back;
        if (std::strcmp(v, "None") == 0) return LightgunMouseAction::None;
        return fallback;
      };
      static const struct { const char* key; u8 src; } justifier_click_keys[] = {
        {"goosestation_justifier_left_click", MCS_LEFT},          {"goosestation_justifier_right_click", MCS_RIGHT},
        {"goosestation_justifier_middle_click", MCS_MIDDLE},      {"goosestation_justifier_button4_click", MCS_BUTTON4},
        {"goosestation_justifier_button5_click", MCS_BUTTON5},    {"goosestation_justifier_wheelup_click", MCS_WHEELUP},
        {"goosestation_justifier_wheeldown_click", MCS_WHEELDOWN},{"goosestation_justifier_hwheelup_click", MCS_HWHEELUP},
        {"goosestation_justifier_hwheeldown_click", MCS_HWHEELDOWN},
      };
      for (const auto& k : justifier_click_keys)
        if (GetVariable(k.key, &value))
          s_justifier_click[k.src] = parse_justifier_action(value, s_justifier_click[k.src]);
    }
    else if (type == "PlayStationMouse")
    {
      if (GetVariable("goosestation_mouse_sensitivity_x", &value))
        si.SetFloatValue(section, "SensitivityX", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_mouse_sensitivity_y", &value))
        si.SetFloatValue(section, "SensitivityY", static_cast<float>(std::atoi(value)) / 100.0f);
    }
    else if (type == "JogCon")
    {
      if (GetVariable("goosestation_jogcon_deadzone", &value))
        si.SetFloatValue(section, "AnalogDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_jogcon_sensitivity", &value))
        si.SetFloatValue(section, "AnalogSensitivity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_jogcon_button_deadzone", &value))
        si.SetFloatValue(section, "ButtonDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_jogcon_steering_deadzone", &value))
        si.SetFloatValue(section, "SteeringHoldDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
    }
    else if (type == "DDGoController")
    {
      if (GetVariable("goosestation_ddgo_deadzone", &value))
        si.SetFloatValue(section, "AnalogDeadzone", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_ddgo_sensitivity", &value))
        si.SetFloatValue(section, "AnalogSensitivity", static_cast<float>(std::atoi(value)) / 100.0f);
      if (GetVariable("goosestation_ddgo_power_transition", &value))
        si.SetIntValue(section, "PowerTransitionFrames", std::atoi(value));
      if (GetVariable("goosestation_ddgo_brake_transition", &value))
        si.SetIntValue(section, "BrakeTransitionFrames", std::atoi(value));
    }
  }

  if (GetVariable("goosestation_memory_card_1_type", &value))
    si.SetStringValue("MemoryCards", "Card1Type", value);

  if (GetVariable("goosestation_memory_card_2_type", &value))
    si.SetStringValue("MemoryCards", "Card2Type", value);

  if (GetVariable("goosestation_memory_card_use_playlist_title", &value))
    si.SetBoolValue("MemoryCards", "UsePlaylistTitle", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cd_read_speedup", &value))
    si.SetUIntValue("CDROM", "ReadSpeedup", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_cd_seek_speedup", &value))
    si.SetUIntValue("CDROM", "SeekSpeedup", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_cdrom_region_check", &value))
    si.SetBoolValue("CDROM", "RegionCheck", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_subq_skew", &value))
    si.SetBoolValue("CDROM", "SubQSkew", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_load_image_to_ram", &value))
    si.SetBoolValue("CDROM", "LoadImageToRAM", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_load_image_patches", &value))
    si.SetBoolValue("CDROM", "LoadImagePatches", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_mute_cd_audio", &value))
    si.SetBoolValue("CDROM", "MuteCDAudio", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_readahead_sectors", &value))
    si.SetUIntValue("CDROM", "ReadaheadSectors", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_cdrom_mechacon_version", &value))
    si.SetStringValue("CDROM", "MechaconVersion", value);

  if (GetVariable("goosestation_cdrom_disable_speedup_on_mdec", &value))
    si.SetBoolValue("CDROM", "DisableSpeedupOnMDEC", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_ignore_host_subcode", &value))
    si.SetBoolValue("CDROM", "IgnoreHostSubcode", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_cdrom_max_read_speedup_cycles", &value))
    si.SetUIntValue("CDROM", "MaxReadSpeedupCycles", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_cdrom_max_seek_speedup_cycles", &value))
    si.SetUIntValue("CDROM", "MaxSeekSpeedupCycles", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_cdrom_allow_booting_without_sbi", &value))
    si.SetBoolValue("CDROM", "AllowBootingWithoutSBIFile", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_replacement_enable", &value))
    si.SetBoolValue("TextureReplacements", "EnableTextureReplacements", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_vram_write_replacement_enable", &value))
    si.SetBoolValue("TextureReplacements", "EnableVRAMWriteReplacements", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_replacement_preload", &value))
    si.SetBoolValue("TextureReplacements", "PreloadTextures", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_replacement_always_track", &value))
    si.SetBoolValue("TextureReplacements", "AlwaysTrackUploads", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_dump_enable", &value))
    si.SetBoolValue("TextureReplacements", "DumpTextures", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_vram_write_dump_enable", &value))
    si.SetBoolValue("TextureReplacements", "DumpVRAMWrites", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_replacement_linear_filter", &value))
    si.SetBoolValue("TextureReplacements", "ReplacementScaleLinearFilter", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_dump_texture_pages", &value))
    si.SetBoolValue("TextureReplacements", "DumpTexturePages", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_dump_full_texture_pages", &value))
    si.SetBoolValue("TextureReplacements", "DumpFullTexturePages", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_dump_force_alpha", &value))
    si.SetBoolValue("TextureReplacements", "DumpTextureForceAlphaChannel", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_vram_write_dump_force_alpha", &value))
    si.SetBoolValue("TextureReplacements", "DumpVRAMWriteForceAlphaChannel", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_dump_replaced", &value))
    si.SetBoolValue("TextureReplacements", "DumpReplacedTextures", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_dump_c16", &value))
    si.SetBoolValue("TextureReplacements", "DumpC16Textures", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_reduce_palette_range", &value))
    si.SetBoolValue("TextureReplacements", "ReducePaletteRange", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_convert_copies_to_writes", &value))
    si.SetBoolValue("TextureReplacements", "ConvertCopiesToWrites", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_texture_max_hash_cache_entries", &value))
    si.SetUIntValue("TextureReplacements", "MaxHashCacheEntries", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_max_hash_cache_vram_mb", &value))
    si.SetUIntValue("TextureReplacements", "MaxHashCacheVRAMUsageMB", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_max_replacement_cache_vram_mb", &value))
    si.SetUIntValue("TextureReplacements", "MaxReplacementCacheVRAMUsage", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_max_vram_write_splits", &value))
    si.SetUIntValue("TextureReplacements", "MaxVRAMWriteSplits", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_max_vram_write_coalesce_width", &value))
    si.SetUIntValue("TextureReplacements", "MaxVRAMWriteCoalesceWidth", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_max_vram_write_coalesce_height", &value))
    si.SetUIntValue("TextureReplacements", "MaxVRAMWriteCoalesceHeight", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_dump_width_threshold", &value))
    si.SetUIntValue("TextureReplacements", "DumpTextureWidthThreshold", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_texture_dump_height_threshold", &value))
    si.SetUIntValue("TextureReplacements", "DumpTextureHeightThreshold", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_vram_write_dump_width_threshold", &value))
    si.SetUIntValue("TextureReplacements", "DumpVRAMWriteWidthThreshold", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_vram_write_dump_height_threshold", &value))
    si.SetUIntValue("TextureReplacements", "DumpVRAMWriteHeightThreshold", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_dma_max_slice_ticks", &value))
    si.SetIntValue("Hacks", "DMAMaxSliceTicks", std::atoi(value));

  if (GetVariable("goosestation_dma_halt_ticks", &value))
    si.SetIntValue("Hacks", "DMAHaltTicks", std::atoi(value));

  if (GetVariable("goosestation_gpu_fifo_size", &value))
    si.SetUIntValue("Hacks", "GPUFIFOSize", static_cast<u32>(std::atoi(value)));

  if (GetVariable("goosestation_gpu_max_run_ahead", &value))
    si.SetIntValue("Hacks", "GPUMaxRunAhead", std::atoi(value));

  if (GetVariable("goosestation_mdec_use_old_routines", &value))
    si.SetBoolValue("Hacks", "UseOldMDECRoutines", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_shader_cache", &value))
    si.SetBoolValue("GPU", "DisableShaderCache", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_dual_source_blend", &value))
    si.SetBoolValue("GPU", "DisableDualSourceBlend", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_framebuffer_fetch", &value))
    si.SetBoolValue("GPU", "DisableFramebufferFetch", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_texture_buffers", &value))
    si.SetBoolValue("GPU", "DisableTextureBuffers", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_texture_copy_to_self", &value))
    si.SetBoolValue("GPU", "DisableTextureCopyToSelf", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_memory_import", &value))
    si.SetBoolValue("GPU", "DisableMemoryImport", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_raster_order_views", &value))
    si.SetBoolValue("GPU", "DisableRasterOrderViews", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_compute_shaders", &value))
    si.SetBoolValue("GPU", "DisableComputeShaders", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_compressed_textures", &value))
    si.SetBoolValue("GPU", "DisableCompressedTextures", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_show_vram", &value))
    si.SetBoolValue("Debug", "ShowVRAM", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_textures", &value))
    si.SetBoolValue("GPU", "DisableTextures", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_gpu_disable_vertex_lighting", &value))
    si.SetBoolValue("GPU", "DisableVertexLighting", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_pcsx_expansion_region", &value))
    si.SetBoolValue("Debug", "PCSXExpansionRegion", std::strcmp(value, "true") == 0);

  if (GetVariable("goosestation_log_level", &value))
    si.SetStringValue("Logging", "LogLevel", value);

  lock.unlock();
  if (System::IsValid())
  {
    System::ApplySettings(false);
  }

  if (pad_type_changed)
  {
    SetInputDescriptors();
    if (s_update_options_display)
      s_update_options_display();
  }
}

void LibretroHost::PushVideoFrame()
{
  if (!s_video_refresh_callback)
    return;

  if (GPU::IsDisplayDisabled())
  {
    s_video_framebuffer.resize(320 * 240);
    std::fill(s_video_framebuffer.begin(), s_video_framebuffer.end(), 0xFF000000u);
    s_video_refresh_callback(s_video_framebuffer.data(), 320, 240, 320 * sizeof(u32));
    return;
  }

  const GSVector2i video_size = GPU::GetCRTCVideoSize();
  u32 frame_w = static_cast<u32>(video_size.x);
  u32 frame_h = static_cast<u32>(video_size.y);
  if (frame_w == 0 || frame_h == 0)
  {
    s_video_refresh_callback(NULL, 320, 240, 320 * sizeof(u32));
    return;
  }
  frame_w = std::min(frame_w, static_cast<u32>(VRAM_WIDTH));
  frame_h = std::min(frame_h, static_cast<u32>(VRAM_HEIGHT));

  const GSVector4i active_rect = GPU::GetCRTCVideoActiveRect();
  const u32 origin_x = static_cast<u32>(active_rect.x);
  const u32 origin_y = static_cast<u32>(active_rect.y);

  const GSVector4i src_rect = GPU::GetCRTCVRAMSourceRect();
  const u32 vram_left = static_cast<u32>(src_rect.x);
  const u32 vram_top = static_cast<u32>(src_rect.y);
  u32 vram_width = static_cast<u32>(src_rect.z) - vram_left;
  u32 vram_height = static_cast<u32>(src_rect.w) - vram_top;
  vram_width = std::min(vram_width, static_cast<u32>(VRAM_WIDTH));
  vram_height = std::min(vram_height, static_cast<u32>(VRAM_HEIGHT));

  if (vram_width == 0 || vram_height == 0)
  {
    s_video_refresh_callback(NULL, 320, 240, 320 * sizeof(u32));
    return;
  }

  const auto [crop_top, crop_bottom] = GetFMVCrop(frame_w, frame_h);
  const u32 cropped_h = frame_h - crop_top - crop_bottom;

  s_video_framebuffer.resize(static_cast<size_t>(frame_w) * cropped_h);
  std::fill(s_video_framebuffer.begin(), s_video_framebuffer.end(), 0xFF000000u);

  const s32 dst_y_offset = static_cast<s32>(origin_y) - static_cast<s32>(crop_top);
  const u32 y_start = (dst_y_offset < 0) ? static_cast<u32>(-dst_y_offset) : 0;
  const s32 y_end_s = static_cast<s32>(cropped_h) - dst_y_offset;
  const u32 y_end = (y_end_s > 0) ? std::min(vram_height, static_cast<u32>(y_end_s)) : 0;
  const u32 x_end = (origin_x < frame_w) ? std::min(vram_width, frame_w - origin_x) : 0;

  const bool is_24bit = GPU::IsDisplayAreaColorDepth24();

  if (is_24bit)
  {
    const u32 src_x_base = GPU::GetDisplayAddressStartX();
    const u32 skip_x = vram_left - src_x_base;

    for (u32 y = y_start; y < y_end; y++)
    {
      const u32 dst_y = static_cast<u32>(dst_y_offset + static_cast<s32>(y));
      const u32 src_y = (vram_top + y) & VRAM_HEIGHT_MASK;
      const u16* src_row = &g_vram[src_y * VRAM_WIDTH];
      u32* dst_row = &s_video_framebuffer[dst_y * frame_w + origin_x];

      for (u32 x = 0; x < x_end; x++)
      {
        const u32 offset = (src_x_base + (((skip_x + x) * 3) / 2));
        const u16 s0 = src_row[offset % VRAM_WIDTH];
        const u16 s1 = src_row[(offset + 1) % VRAM_WIDTH];
        const u8 shift = static_cast<u8>((skip_x + x) & 1u) * 8;
        const u32 rgb = ((static_cast<u32>(s1) << 16) | static_cast<u32>(s0)) >> shift;

        const u8 r = static_cast<u8>(rgb);
        const u8 g = static_cast<u8>(rgb >> 8);
        const u8 b = static_cast<u8>(rgb >> 16);

        dst_row[x] = 0xFF000000u | (static_cast<u32>(r) << 16) | (static_cast<u32>(g) << 8) | static_cast<u32>(b);
      }
    }
  }
  else
  {
    for (u32 y = y_start; y < y_end; y++)
    {
      const u32 dst_y = static_cast<u32>(dst_y_offset + static_cast<s32>(y));
      const u32 src_y = (vram_top + y) & VRAM_HEIGHT_MASK;
      u32* dst_row = &s_video_framebuffer[dst_y * frame_w + origin_x];

      for (u32 x = 0; x < x_end; x++)
      {
        const u32 src_x = (vram_left + x) & VRAM_WIDTH_MASK;
        const u16 pixel = g_vram[src_y * VRAM_WIDTH + src_x];

        const u8 r = static_cast<u8>(((pixel & 0x1F) * 527 + 23) >> 6);
        const u8 g = static_cast<u8>((((pixel >> 5) & 0x1F) * 527 + 23) >> 6);
        const u8 b = static_cast<u8>((((pixel >> 10) & 0x1F) * 527 + 23) >> 6);

        dst_row[x] = 0xFF000000u | (static_cast<u32>(r) << 16) | (static_cast<u32>(g) << 8) | static_cast<u32>(b);
      }
    }
  }

  s_video_refresh_callback(s_video_framebuffer.data(), frame_w, cropped_h, frame_w * sizeof(u32));
}

#ifdef __SWITCH__
bool LibretroHost::SetupDeko3DHWRender()
{
  retro_hw_render_callback cb = {};
  cb.context_type        = RETRO_HW_CONTEXT_DEKO3D;
  cb.context_reset       = &LibretroHost::Deko3DHWContextReset;
  cb.context_destroy     = &LibretroHost::Deko3DHWContextDestroy;
  cb.bottom_left_origin  = false;
  if (!s_environment_callback(RETRO_ENVIRONMENT_SET_HW_RENDER, &cb))
  {
    LibretroLog(RETRO_LOG_WARN,
                "[GooseStation] SET_HW_RENDER(DEKO3D) rejected; falling back to CPU readback\n");
    return false;
  }
  s_deko3d_hw_path_enabled = true;
  s_hw_render_enabled = true;
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deko3D HW-direct: SET_HW_RENDER ok, boot deferred to context_reset\n");
  return true;
}

void RETRO_CALLCONV LibretroHost::Deko3DHWContextDestroy()
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deko3D HW context destroy\n");
  if (g_gpu_device)
    System::FreeRunaheadBridge();
  s_deko3d_iface = nullptr;
  s_hw_context_valid = false;
}

void RETRO_CALLCONV LibretroHost::Deko3DHWContextReset()
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deko3D HW context reset\n");

  retro_hw_render_interface* ri = nullptr;
  if (!s_environment_callback(RETRO_ENVIRONMENT_GET_HW_RENDER_INTERFACE, &ri)
      || !ri
      || ri->interface_type    != RETRO_HW_RENDER_INTERFACE_DEKO3D
      || ri->interface_version != RETRO_HW_RENDER_INTERFACE_DEKO3D_VERSION)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to get Deko3D HW render interface\n");
    s_hw_context_valid = false;
    return;
  }
  s_deko3d_iface = reinterpret_cast<const retro_hw_render_interface_deko3d*>(ri);
  s_hw_context_valid = true;

  Deko3DDevice::SetExternalDevice(s_deko3d_iface->device);
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deko3D HW iface acquired: type=%d version=%u; external device wired\n",
              (int)s_deko3d_iface->interface_type, s_deko3d_iface->interface_version);

  if (s_deferred_boot_pending)
  {
    if (!PerformDeferredBoot())
    {
      s_hw_context_valid = false;
      return;
    }

    LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deferred boot completed under shared Deko3D device\n");
  }
}

void LibretroHost::PushDeko3DHWVideoFrame()
{
  if (!s_video_refresh_callback || !g_gpu_device
      || g_gpu_device->GetRenderAPI() != RenderAPI::Deko3D)
    return;

  if (!s_deko3d_iface)
  {
    s_video_refresh_callback(nullptr,
                             s_last_geometry_width  ? s_last_geometry_width  : 320,
                             s_last_geometry_height ? s_last_geometry_height : 240,
                             0);
    return;
  }

  if (GPU::IsDisplayDisabled() || !VideoPresenter::HasDisplayTexture())
  {
    s_video_refresh_callback(RETRO_HW_FRAME_BUFFER_VALID,
                             s_last_geometry_width  ? s_last_geometry_width  : 320,
                             s_last_geometry_height ? s_last_geometry_height : 240,
                             0);
    return;
  }

  GPUTexture* const display_texture = VideoPresenter::GetDisplayTexture();
  GSVector4i display_rect           = VideoPresenter::GetDisplayTextureRect();
  u32 width  = static_cast<u32>(display_rect.z - display_rect.x);
  u32 height = static_cast<u32>(display_rect.w - display_rect.y);
  if (width == 0 || height == 0 || !display_texture)
  {
    s_video_refresh_callback(nullptr, 320, 240, 0);
    return;
  }

  const auto [crop_top, crop_bottom] = GetFMVCrop(width, height);
  if (crop_top + crop_bottom > 0)
  {
    display_rect.y += static_cast<s32>(crop_top);
    display_rect.w -= static_cast<s32>(crop_bottom);
    height -= (crop_top + crop_bottom);
  }

  auto* dk_device = static_cast<Deko3DDevice*>(g_gpu_device.get());

  const u32 submit_idx = dk_device->GetCurrentFrameIndex();

  {
    const u32 prev_slot = (submit_idx + Deko3DDevice::NUM_COMMAND_BUFFERS - 1) %
                          Deko3DDevice::NUM_COMMAND_BUFFERS;
    if (dk_device->IsReleaseFenceValid(prev_slot))
      dkQueueWaitFence(dk_device->GetDkQueue(), dk_device->GetReleaseFence(prev_slot));
  }

  dk_device->SubmitCommandBuffer(false);
  {
    const Deko3DTexture* const dk_tex = static_cast<const Deko3DTexture*>(display_texture);
    retro_deko3d_image img = {};
    img.image                = &dk_tex->GetImage();
    img.width                = width;
    img.height               = height;
    img.src_x                = static_cast<unsigned>(display_rect.x);
    img.src_y                = static_cast<unsigned>(display_rect.y);
    img.image_width          = dk_tex->GetWidth();
    img.image_height         = dk_tex->GetHeight();
    img.display_aspect_ratio = 0.0f;
    s_deko3d_iface->set_image(s_deko3d_iface->handle, &img,
                              dk_device->GetFrameFence(submit_idx),
                              dk_device->GetReleaseFence(submit_idx));
    dk_device->MarkReleaseFenceValid(submit_idx);
    const unsigned cb_w = s_last_geometry_width  ? s_last_geometry_width  : 320;
    const unsigned cb_h = s_last_geometry_height ? s_last_geometry_height : 240;
    s_video_refresh_callback(RETRO_HW_FRAME_BUFFER_VALID, cb_w, cb_h, 0);
  }
}

void LibretroHost::PushDeko3DVideoFrame()
{
  if (!s_video_refresh_callback || !g_gpu_device)
    return;

  {
    static u32 skip_count = 0;
    static u32 last_log = 0;
    const bool disp_off = GPU::IsDisplayDisabled();
    const bool no_tex = !VideoPresenter::HasDisplayTexture();
    if (disp_off || no_tex)
    {
      ++skip_count;
      if (skip_count - last_log >= 60)
      {
        WARNING_LOG("PushFrame skipped {}x (disp_off={} no_tex={})", skip_count - last_log, disp_off, no_tex);
        last_log = skip_count;
      }
      s_video_refresh_callback(nullptr, s_last_geometry_width ? s_last_geometry_width : 320,
                               s_last_geometry_height ? s_last_geometry_height : 240,
                               (s_last_geometry_width ? s_last_geometry_width : 320) * sizeof(u32));
      return;
    }
  }

  GPUTexture* const display_texture = VideoPresenter::GetDisplayTexture();
  GSVector4i display_rect = VideoPresenter::GetDisplayTextureRect();
  u32 width = static_cast<u32>(display_rect.z - display_rect.x);
  u32 height = static_cast<u32>(display_rect.w - display_rect.y);
  if (width == 0 || height == 0)
  {
    s_video_refresh_callback(nullptr, 320, 240, 320 * sizeof(u32));
    return;
  }

  const GPUTextureFormat tex_format = display_texture->GetFormat();
  if (tex_format != GPUTextureFormat::BGRA8)
  {
    static bool warned = false;
    if (!warned)
    {
      WARNING_LOG("Deko3D display texture is {}, expected BGRA8 — colors may swap",
                  GPUTexture::GetFormatName(tex_format));
      warned = true;
    }
  }

  const auto [crop_top, crop_bottom] = GetFMVCrop(width, height);
  const u32 src_x = static_cast<u32>(display_rect.x);
  const u32 src_y = static_cast<u32>(display_rect.y) + crop_top;
  const u32 cropped_height = height - crop_top - crop_bottom;

  const u32 pitch = width * sizeof(u32);

  s_video_framebuffer.resize(static_cast<size_t>(width) * cropped_height);

  std::unique_ptr<GPUDownloadTexture> dltex;
  if (g_gpu_device->GetFeatures().memory_import)
  {
    dltex = g_gpu_device->CreateDownloadTexture(width, cropped_height, tex_format, s_video_framebuffer.data(),
                                                s_video_framebuffer.size() * sizeof(u32), pitch);
  }
  if (!dltex)
    dltex = g_gpu_device->CreateDownloadTexture(width, cropped_height, tex_format);
  if (!dltex)
  {
    ERROR_LOG("CreateDownloadTexture failed for {}x{}", width, cropped_height);
    s_video_refresh_callback(nullptr, width, cropped_height, pitch);
    return;
  }
  dltex->CopyFromTexture(0, 0, display_texture, src_x, src_y, width, cropped_height, 0, 0, !dltex->IsImported());
  if (!dltex->ReadTexels(0, 0, width, cropped_height, s_video_framebuffer.data(), pitch))
  {
    ERROR_LOG("ReadTexels failed for {}x{}", width, cropped_height);
    s_video_refresh_callback(nullptr, width, cropped_height, pitch);
    return;
  }

#ifdef __SWITCH__
  {
    u32* pixels = reinterpret_cast<u32*>(s_video_framebuffer.data());
    const u32 count = width * cropped_height;
    for (u32 i = 0; i < count; ++i)
    {
      const u32 v = pixels[i];
      pixels[i] = (v & 0xFF00FF00u) | ((v & 0x00FF0000u) >> 16) | ((v & 0x000000FFu) << 16);
    }
  }
#endif

  s_video_refresh_callback(s_video_framebuffer.data(), width, cropped_height, pitch);
}
#endif

void LibretroHost::PushAudioSamples(bool forward)
{
  if (!s_audio_sample_batch_callback)
    return;

  CoreAudioStream& stream = SPU::GetOutputStream();
  const u32 available = stream.GetBufferedFramesRelaxed();
  if (available == 0)
    return;

  const u32 frames_to_read = std::min(available, AUDIO_BUFFER_MAX_FRAMES);
  s_audio_buffer.resize(frames_to_read * 2); // stereo

  const u32 frames_read = stream.DrainSamples(s_audio_buffer.data(), frames_to_read);
  if (forward && frames_read > 0)
    s_audio_sample_batch_callback(s_audio_buffer.data(), frames_read);
}

void LibretroHost::ExecuteWithInternalRunahead()
{
  u32 frames = s_internal_runahead_frames;
  if (frames == 0)
  {
    System::Execute();
    return;
  }

  u32 cap = frames;
  CPU::PGXP::SetForceSavePGXPState(true);
  const u32 allocated_cap = System::AllocateRunaheadBridgeSlots(cap);
  if (allocated_cap == 0)
  {
    System::FreeRunaheadBridge();
    s_internal_runahead_frames = 0;
    s_ir_ring_count = 0;
    s_ir_ring_head = 0;
    s_ir_have_digest = false;
    retro_variable var = {"goosestation_internal_runahead", "Disabled"};
    s_environment_callback(RETRO_ENVIRONMENT_SET_VARIABLE, &var);
    Trainer::ShowMessage("Internal Run-Ahead disabled: insufficient GPU memory for one frame");
    System::Execute();
    return;
  }

  if (allocated_cap < cap)
  {
    frames = allocated_cap;
    cap = allocated_cap;
    s_internal_runahead_frames = frames;
    s_ir_ring_count = 0;
    s_ir_ring_head = 0;
    s_ir_have_digest = false;

    char value[16];
    std::snprintf(value, sizeof(value), "%u", frames);
    retro_variable var = {"goosestation_internal_runahead", value};
    s_environment_callback(RETRO_ENVIRONMENT_SET_VARIABLE, &var);

    char message[96];
    std::snprintf(message, sizeof(message), "Internal Run-Ahead clamped to %u frame%s by available GPU memory",
                  frames, frames == 1 ? "" : "s");
    Trainer::ShowMessage(message);
  }

  const auto step_one_frame = []() {
    s_frame_done = false;
    s_shutdown_requested = false;
    if (System::IsPaused())
      System::PauseSystem(false);
    System::Execute();
  };
  const auto save_to_ring = [cap]() {
    if (System::SaveRunaheadBridgeSlot(s_ir_ring_head))
    {
      s_ir_ring_head = (s_ir_ring_head + 1) % cap;
      if (s_ir_ring_count < cap)
        s_ir_ring_count++;
    }
  };

  u32 digest = 2166136261u;
  if (s_input_state_callback)
  {
    for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
    {
      if (!System::GetController(port))
        continue;
      const u16 mask = static_cast<u16>(s_input_state_callback(port, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_MASK));
      digest = (digest ^ mask) * 16777619u;

      if (s_internal_runahead_analog)
      {
        static constexpr u32 axes[4][2] = {
          {RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X},
          {RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y},
          {RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X},
          {RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y},
        };
        for (const auto& a : axes)
        {
          const s16 v = static_cast<s16>(s_input_state_callback(port, RETRO_DEVICE_ANALOG, a[0], a[1]));
          const u16 q = static_cast<u16>(v >> 12); // ~16 buckets; small drift stays in bucket 0
          digest = (digest ^ q) * 16777619u;
        }
      }
    }
  }
  const bool input_changed = s_ir_have_digest && (digest != s_ir_input_digest);
  s_ir_input_digest = digest;
  s_ir_have_digest = true;

  if (input_changed && s_ir_ring_count > 0)
  {
    const u32 replay_count = s_ir_ring_count + 1;
    const u32 oldest = (s_ir_ring_head + cap - s_ir_ring_count) % cap;
    if (System::LoadRunaheadBridgeSlot(oldest))
    {
      s_ir_ring_head = 0;
      s_ir_ring_count = 0;
      SPU::SetAudioOutputMuted(true);
      for (u32 i = 0; i < replay_count; i++)
      {
        save_to_ring();
        if (i + 1 == replay_count)
          SPU::SetAudioOutputMuted(false);
        step_one_frame();
      }
      SPU::SetAudioOutputMuted(false);
      return;
    }
    s_ir_ring_head = 0;
    s_ir_ring_count = 0;
  }

  save_to_ring();
  step_one_frame();
}

void LibretroHost::SyncAnalogModeOption()
{
  if (!System::IsValid())
    return;

  AnalogController* first = nullptr;
  for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
  {
    Controller* c = System::GetController(port);
    if (c && c->GetType() == ControllerType::AnalogController)
    {
      first = static_cast<AnalogController*>(c);
      break;
    }
  }
  if (!first)
    return;

  const char* val = nullptr;
  if (!GetVariable("goosestation_analog_enabled", &val))
    return;
  const int opt = (std::strcmp(val, "Enabled") == 0) ? 1 : 0;
  const int actual = first->IsAnalogModeEnabled() ? 1 : 0;

  const bool first_sync = (s_analog_enabled_last < 0);
  const bool user_changed = !first_sync && (opt != s_analog_enabled_last);
  s_analog_enabled_last = opt;

  if (user_changed)
  {
    for (u32 port = 0; port < NUM_CONTROLLER_AND_CARD_PORTS; port++)
    {
      Controller* c = System::GetController(port);
      if (c && c->GetType() == ControllerType::AnalogController)
      {
        auto* a = static_cast<AnalogController*>(c);
        if ((a->IsAnalogModeEnabled() ? 1 : 0) != opt)
          a->ToggleAnalogMode();
      }
    }
  }

  if (actual != opt)
  {
    retro_variable var = {"goosestation_analog_enabled", actual ? "Enabled" : "Disabled"};
    s_environment_callback(RETRO_ENVIRONMENT_SET_VARIABLE, &var);
  }
}


bool LibretroHost::SetupHWRender()
{
  s_hw_render_callback = {};
#if defined(__ANDROID__)
  s_hw_render_callback.context_type = RETRO_HW_CONTEXT_OPENGLES3;
  s_hw_render_callback.version_major = 3;
  s_hw_render_callback.version_minor = 0;
#else
  s_hw_render_callback.context_type = RETRO_HW_CONTEXT_OPENGL_CORE;
  s_hw_render_callback.version_major = 3;
  s_hw_render_callback.version_minor = 3;
#endif
  s_hw_render_callback.context_reset = LibretroHost::HWContextReset;
  s_hw_render_callback.context_destroy = LibretroHost::HWContextDestroy;
  s_hw_render_callback.bottom_left_origin = true;
  s_hw_render_callback.depth = true;
  s_hw_render_callback.stencil = true;
  s_hw_render_callback.cache_context = false;

  if (!s_environment_callback(RETRO_ENVIRONMENT_SET_HW_RENDER, &s_hw_render_callback))
  {
    LibretroLog(RETRO_LOG_WARN, "[GooseStation] Frontend rejected HW render request, falling back to software\n");
    s_hw_render_callback = {};
    return false;
  }

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] HW render context negotiated (OpenGL 3.3 Core)\n");
  s_hw_render_enabled = true;
  return true;
}

void LibretroHost::CreateDisplayGLResources()
{
#ifdef __ANDROID__
  const char* vs_src = R"(#version 300 es
precision highp float;
uniform vec4 u_src_rect;
out vec2 v_tex0;
void main() {
vec2 pos = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
v_tex0 = u_src_rect.xy + pos * u_src_rect.zw;
gl_Position = vec4(pos * vec2(2.0f, -2.0f) + vec2(-1.0f, 1.0f), 0.0f, 1.0f);
}
)";
  const char* fs_src = R"(#version 300 es
precision highp float;
uniform sampler2D samp0;
in vec2 v_tex0;
out vec4 o_col0;
void main() {
o_col0 = vec4(texture(samp0, v_tex0).rgb, 1.0);
}
)";
#else
  const char* vs_src = R"(
    #version 330 core
    uniform vec4 u_src_rect;
    out vec2 v_tex0;
    void main() {
      vec2 pos = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
      v_tex0 = u_src_rect.xy + pos * u_src_rect.zw;
      gl_Position = vec4(pos * vec2(2.0f, -2.0f) + vec2(-1.0f, 1.0f), 0.0f, 1.0f);
    }
  )";
  const char* fs_src = R"(
    #version 330 core
    uniform sampler2D samp0;
    in vec2 v_tex0;
    out vec4 o_col0;
    void main() {
      o_col0 = vec4(texture(samp0, v_tex0).rgb, 1.0);
    }
  )";
#endif
  GLuint vs = glCreateShader(GL_VERTEX_SHADER);
  glShaderSource(vs, 1, &vs_src, nullptr);
  glCompileShader(vs);
  GLint compile_status = 0;
  glGetShaderiv(vs, GL_COMPILE_STATUS, &compile_status);
  if (!compile_status)
  {
    GLint len = 0;
    glGetShaderiv(vs, GL_INFO_LOG_LENGTH, &len);
    std::string log(len, '\0');
    glGetShaderInfoLog(vs, len, &len, log.data());
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] VS compile failed: %s", log.c_str());
  }

  GLuint fs = glCreateShader(GL_FRAGMENT_SHADER);
  glShaderSource(fs, 1, &fs_src, nullptr);
  glCompileShader(fs);
  s_display_program = glCreateProgram();
  glAttachShader(s_display_program, vs);
  glAttachShader(s_display_program, fs);
#ifndef __ANDROID__
  glBindFragDataLocation(s_display_program, 0, "o_col0");
#endif
  glLinkProgram(s_display_program);

  GLint link_status = 0;
  glGetProgramiv(s_display_program, GL_LINK_STATUS, &link_status);
  if (!link_status)
  {
    GLint len = 0;
    glGetProgramiv(s_display_program, GL_INFO_LOG_LENGTH, &len);
    std::string log(len, '\0');
    glGetProgramInfoLog(s_display_program, len, &len, log.data());
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Display program link failed: %s", log.c_str());
  }

  glDeleteShader(vs);
  glDeleteShader(fs);
  s_display_uniform_src_rect = glGetUniformLocation(s_display_program, "u_src_rect");
  glUseProgram(s_display_program);
  GLint samp_loc = glGetUniformLocation(s_display_program, "samp0");
  if (samp_loc >= 0)
    glUniform1i(samp_loc, 0);
  glUseProgram(0);
  glGenVertexArrays(1, &s_display_vao);

  glGenSamplers(1, &s_display_nearest_sampler);
  glSamplerParameteri(s_display_nearest_sampler, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
  glSamplerParameteri(s_display_nearest_sampler, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glSamplerParameteri(s_display_nearest_sampler, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glSamplerParameteri(s_display_nearest_sampler, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);

  glGenSamplers(1, &s_display_linear_sampler);
  glSamplerParameteri(s_display_linear_sampler, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glSamplerParameteri(s_display_linear_sampler, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  glSamplerParameteri(s_display_linear_sampler, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glSamplerParameteri(s_display_linear_sampler, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
}

void LibretroHost::DestroyDisplayGLResources()
{
  if (s_display_program)
  {
    glDeleteProgram(s_display_program);
    s_display_program = 0;
  }
  if (s_display_vao)
  {
    glDeleteVertexArrays(1, &s_display_vao);
    s_display_vao = 0;
  }
  if (s_display_nearest_sampler)
  {
    glDeleteSamplers(1, &s_display_nearest_sampler);
    s_display_nearest_sampler = 0;
  }
  if (s_display_linear_sampler)
  {
    glDeleteSamplers(1, &s_display_linear_sampler);
    s_display_linear_sampler = 0;
  }
}

void RETRO_CALLCONV LibretroHost::HWContextReset()
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] HW context reset\n");
  s_hw_context_valid = true;

  if (s_deferred_boot_pending)
  {
    if (!PerformDeferredBoot())
      return;

    CreateDisplayGLResources();

    LibretroLog(RETRO_LOG_INFO, "[GooseStation] HW render: game booted successfully\n");
  }
  else if (s_context_lost)
  {
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] Recreating GPU backend after GL context loss...\n");
    s_context_lost = false;

    if (System::IsValid())
    {
      VideoThread::UpdateGameInfo(System::GetGameTitle(), System::GetGameSerial(),
                                  System::GetGamePath(), System::GetGameHash());
    }

    CreateDisplayGLResources();

    Error error;
    if (!VideoThread::CreateGPUBackend(g_settings.gpu_renderer, true, std::nullopt, &error))
    {
      LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to recreate GPU backend: %s\n",
                  error.GetDescription().c_str());
      return;
    }

    GPU::UpdateDisplay(false);
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] GPU backend recreated after GL context loss\n");
  }
}

void RETRO_CALLCONV LibretroHost::HWContextDestroy()
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] HW context destroyed\n");
  s_hw_context_valid = false;

  DestroyDisplayGLResources();

  if (g_gpu_device)
    System::FreeRunaheadBridge();

  if (g_gpu_device && System::IsValid())
  {
    VideoThread::DestroyGPUBackend();
    s_context_lost = true;
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] GPU backend destroyed, system kept alive for context restore\n");
  }
  else if (g_gpu_device)
  {
    System::ShutdownSystem(false);
  }
}

#ifdef ENABLE_VULKAN


static const VkApplicationInfo* GetVulkanApplicationInfo()
{
  static VkApplicationInfo app_info{VK_STRUCTURE_TYPE_APPLICATION_INFO};
  app_info.pApplicationName = "GooseStation";
  app_info.applicationVersion = VK_MAKE_VERSION(1, 0, 0);
  app_info.pEngineName = "GooseStation";
  app_info.engineVersion = VK_MAKE_VERSION(1, 0, 0);
  app_info.apiVersion = VK_API_VERSION_1_0;
  return &app_info;
}

static bool RETRO_CALLCONV VulkanCreateDevice(struct retro_vulkan_context* context, VkInstance instance,
                                               VkPhysicalDevice gpu, VkSurfaceKHR surface,
                                               PFN_vkGetInstanceProcAddr get_instance_proc_addr,
                                               const char** required_device_extensions,
                                               unsigned num_required_device_extensions,
                                               const char** required_device_layers,
                                               unsigned num_required_device_layers,
                                               const VkPhysicalDeviceFeatures* required_features)
{
  Error error;
  if (!VulkanLoader::AdoptExternalInstance(instance, get_instance_proc_addr, &error))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] AdoptExternalInstance failed: %s\n", error.GetDescription().c_str());
    return false;
  }

  if (gpu == VK_NULL_HANDLE)
  {
    u32 gpu_count = 0;
    vkEnumeratePhysicalDevices(instance, &gpu_count, nullptr);
    if (gpu_count == 0)
    {
      LibretroLog(RETRO_LOG_ERROR, "[GooseStation] No Vulkan physical devices found\n");
      return false;
    }
    std::vector<VkPhysicalDevice> gpus(gpu_count);
    vkEnumeratePhysicalDevices(instance, &gpu_count, gpus.data());
    gpu = gpus[0];
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] No GPU specified, using first device\n");
  }

  u32 queue_family_count = 0;
  vkGetPhysicalDeviceQueueFamilyProperties(gpu, &queue_family_count, nullptr);
  std::vector<VkQueueFamilyProperties> queue_families(queue_family_count);
  vkGetPhysicalDeviceQueueFamilyProperties(gpu, &queue_family_count, queue_families.data());

  u32 graphics_queue_family = UINT32_MAX;
  for (u32 i = 0; i < queue_family_count; i++)
  {
    if (queue_families[i].queueFlags & VK_QUEUE_GRAPHICS_BIT)
    {
      graphics_queue_family = i;
      break;
    }
  }
  if (graphics_queue_family == UINT32_MAX)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] No graphics queue family found\n");
    return false;
  }

  u32 avail_ext_count = 0;
  vkEnumerateDeviceExtensionProperties(gpu, nullptr, &avail_ext_count, nullptr);
  std::vector<VkExtensionProperties> avail_extensions(avail_ext_count);
  vkEnumerateDeviceExtensionProperties(gpu, nullptr, &avail_ext_count, avail_extensions.data());

  const auto IsAvailable = [&avail_extensions](const char* name) {
    return std::find_if(avail_extensions.begin(), avail_extensions.end(),
                        [name](const VkExtensionProperties& p) {
                          return std::strcmp(name, p.extensionName) == 0;
                        }) != avail_extensions.end();
  };

  static const char* const s_duckstation_extensions[] = {
    VK_KHR_DRIVER_PROPERTIES_EXTENSION_NAME,
    VK_EXT_MEMORY_BUDGET_EXTENSION_NAME,
    VK_EXT_RASTERIZATION_ORDER_ATTACHMENT_ACCESS_EXTENSION_NAME,
    VK_ARM_RASTERIZATION_ORDER_ATTACHMENT_ACCESS_EXTENSION_NAME,
    VK_KHR_DEPTH_STENCIL_RESOLVE_EXTENSION_NAME,
    VK_KHR_CREATE_RENDERPASS_2_EXTENSION_NAME,
    VK_KHR_DYNAMIC_RENDERING_EXTENSION_NAME,
    VK_KHR_DYNAMIC_RENDERING_LOCAL_READ_EXTENSION_NAME,
    VK_KHR_PUSH_DESCRIPTOR_EXTENSION_NAME,
    VK_EXT_EXTERNAL_MEMORY_HOST_EXTENSION_NAME,
    VK_EXT_FRAGMENT_SHADER_INTERLOCK_EXTENSION_NAME,
    VK_KHR_MAINTENANCE_4_EXTENSION_NAME,
    VK_KHR_MAINTENANCE_5_EXTENSION_NAME,
  };

  std::vector<const char*> all_extensions;
  for (unsigned i = 0; i < num_required_device_extensions; i++)
    all_extensions.push_back(required_device_extensions[i]);

  for (const char* ext : s_duckstation_extensions)
  {
    if (!IsAvailable(ext))
      continue;
    bool already = false;
    for (const char* existing : all_extensions)
    {
      if (std::strcmp(ext, existing) == 0)
      {
        already = true;
        break;
      }
    }
    if (!already)
      all_extensions.push_back(ext);
  }

  const float queue_priority = 1.0f;
  VkDeviceQueueCreateInfo queue_ci = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
  queue_ci.queueFamilyIndex = graphics_queue_family;
  queue_ci.queueCount = 1;
  queue_ci.pQueuePriorities = &queue_priority;

  VkPhysicalDeviceFeatures device_features = {};
  vkGetPhysicalDeviceFeatures(gpu, &device_features);
  if (required_features)
  {
    const auto* req = reinterpret_cast<const VkBool32*>(required_features);
    auto* dst = reinterpret_cast<VkBool32*>(&device_features);
    for (size_t i = 0; i < sizeof(VkPhysicalDeviceFeatures) / sizeof(VkBool32); i++)
      dst[i] |= req[i];
  }

  VkDeviceCreateInfo device_ci = {VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO};
  device_ci.queueCreateInfoCount = 1;
  device_ci.pQueueCreateInfos = &queue_ci;
  device_ci.enabledExtensionCount = static_cast<u32>(all_extensions.size());
  device_ci.ppEnabledExtensionNames = all_extensions.data();
  device_ci.enabledLayerCount = num_required_device_layers;
  device_ci.ppEnabledLayerNames = required_device_layers;
  device_ci.pEnabledFeatures = &device_features;

  VkDevice device;
  VkResult res = vkCreateDevice(gpu, &device_ci, nullptr, &device);
  if (res != VK_SUCCESS)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] vkCreateDevice failed: %d\n", static_cast<int>(res));
    return false;
  }

  if (!VulkanLoader::LoadDeviceFunctions(device, &error))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] LoadDeviceFunctions failed: %s\n", error.GetDescription().c_str());
    vkDestroyDevice(device, nullptr);
    return false;
  }

  VkQueue queue;
  vkGetDeviceQueue(device, graphics_queue_family, 0, &queue);

  LibretroHost::s_vulkan_instance = instance;
  LibretroHost::s_vulkan_physical_device = gpu;
  LibretroHost::s_vulkan_device = device;
  LibretroHost::s_vulkan_queue = queue;
  LibretroHost::s_vulkan_queue_family_index = graphics_queue_family;

  context->gpu = gpu;
  context->device = device;
  context->queue = queue;
  context->queue_family_index = graphics_queue_family;
  context->presentation_queue = queue;
  context->presentation_queue_family_index = graphics_queue_family;

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Vulkan device created (queue family %u)\n", graphics_queue_family);
  return true;
}

static retro_hw_render_context_negotiation_interface_vulkan s_vulkan_negotiation_interface = {
  RETRO_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE_VULKAN,  // interface_type
  1,                                                      // interface_version
  GetVulkanApplicationInfo,                               // get_application_info
  VulkanCreateDevice,                                     // create_device
  nullptr                                                 // destroy_device
};

bool LibretroHost::SetupVulkanHWRender()
{
  s_hw_render_callback = {};
  s_hw_render_callback.context_type = RETRO_HW_CONTEXT_VULKAN;
  s_hw_render_callback.version_major = VK_API_VERSION_1_0;
  s_hw_render_callback.version_minor = 0;
  s_hw_render_callback.context_reset = LibretroHost::VulkanHWContextReset;
  s_hw_render_callback.context_destroy = LibretroHost::VulkanHWContextDestroy;
  s_hw_render_callback.bottom_left_origin = false;
  s_hw_render_callback.depth = false;
  s_hw_render_callback.stencil = false;
  s_hw_render_callback.cache_context = false;

  if (!s_environment_callback(RETRO_ENVIRONMENT_SET_HW_RENDER, &s_hw_render_callback))
  {
    LibretroLog(RETRO_LOG_WARN, "[GooseStation] Frontend rejected Vulkan HW render request\n");
    s_hw_render_callback = {};
    return false;
  }

  if (!s_environment_callback(RETRO_ENVIRONMENT_SET_HW_RENDER_CONTEXT_NEGOTIATION_INTERFACE,
                              &s_vulkan_negotiation_interface))
  {
    LibretroLog(RETRO_LOG_WARN, "[GooseStation] Frontend rejected Vulkan context negotiation interface\n");
    s_hw_render_callback = {};
    return false;
  }

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Vulkan HW render context negotiated\n");
  s_hw_render_enabled = true;
  s_using_vulkan_renderer = true;
  return true;
}

void RETRO_CALLCONV LibretroHost::VulkanHWContextReset()
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Vulkan HW context reset\n");
  s_hw_context_valid = true;

  retro_hw_render_interface* ri = nullptr;
  if (!s_environment_callback(RETRO_ENVIRONMENT_GET_HW_RENDER_INTERFACE, &ri) ||
      ri->interface_type != RETRO_HW_RENDER_INTERFACE_VULKAN ||
      ri->interface_version != RETRO_HW_RENDER_INTERFACE_VULKAN_VERSION)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to get Vulkan HW render interface\n");
    s_hw_context_valid = false;
    return;
  }
  s_vulkan_render_interface = reinterpret_cast<const retro_hw_render_interface_vulkan*>(ri);

  if (s_deferred_boot_pending)
  {
    if (!PerformDeferredBoot())
    {
      s_hw_context_valid = false;
      return;
    }

    LibretroLog(RETRO_LOG_INFO, "[GooseStation] Vulkan HW render: game booted successfully\n");
  }
  else if (s_context_lost)
  {
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] Recreating GPU backend after context loss...\n");
    s_context_lost = false;

    if (System::IsValid())
    {
      VideoThread::UpdateGameInfo(System::GetGameTitle(), System::GetGameSerial(),
                                  System::GetGamePath(), System::GetGameHash());
    }

    Error error;
    if (!VideoThread::CreateGPUBackend(g_settings.gpu_renderer, true, std::nullopt, &error))
    {
      LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to recreate GPU backend: %s\n",
                  error.GetDescription().c_str());
      return;
    }

    GPU::UpdateDisplay(false);
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] GPU backend recreated after context loss\n");
  }
}

void RETRO_CALLCONV LibretroHost::VulkanHWContextDestroy()
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Vulkan HW context destroyed\n");
  s_hw_context_valid = false;

  DestroyVulkanPresentationImage();

  if (g_gpu_device)
    System::FreeRunaheadBridge();

  if (g_gpu_device && System::IsValid())
  {
    VideoThread::DestroyGPUBackend();
    s_context_lost = true;
    LibretroLog(RETRO_LOG_INFO, "[GooseStation] GPU backend destroyed, system kept alive for context restore\n");
  }
  else if (g_gpu_device)
  {
    System::ShutdownSystem(false);
  }

  s_vulkan_render_interface = nullptr;
}

void LibretroHost::DestroyVulkanPresentationImage()
{
  if (s_vulkan_presentation_view != VK_NULL_HANDLE)
  {
    vkDestroyImageView(s_vulkan_device, s_vulkan_presentation_view, nullptr);
    s_vulkan_presentation_view = VK_NULL_HANDLE;
  }
  if (s_vulkan_presentation_image != VK_NULL_HANDLE)
  {
    vkDestroyImage(s_vulkan_device, s_vulkan_presentation_image, nullptr);
    s_vulkan_presentation_image = VK_NULL_HANDLE;
  }
  if (s_vulkan_presentation_memory != VK_NULL_HANDLE)
  {
    vkFreeMemory(s_vulkan_device, s_vulkan_presentation_memory, nullptr);
    s_vulkan_presentation_memory = VK_NULL_HANDLE;
  }
  s_vulkan_presentation_width = 0;
  s_vulkan_presentation_height = 0;
  s_vulkan_retro_image = {};
}

void LibretroHost::EnsureVulkanPresentationImage(u32 width, u32 height)
{
  if (s_vulkan_presentation_width == width && s_vulkan_presentation_height == height &&
      s_vulkan_presentation_image != VK_NULL_HANDLE)
    return;

  if (s_vulkan_presentation_image != VK_NULL_HANDLE)
  {
    vkDeviceWaitIdle(s_vulkan_device);
    DestroyVulkanPresentationImage();
  }

  VkImageCreateInfo image_ci = {VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
  image_ci.imageType = VK_IMAGE_TYPE_2D;
  image_ci.format = VK_FORMAT_B8G8R8A8_UNORM;
  image_ci.extent = {width, height, 1};
  image_ci.mipLevels = 1;
  image_ci.arrayLayers = 1;
  image_ci.samples = VK_SAMPLE_COUNT_1_BIT;
  image_ci.tiling = VK_IMAGE_TILING_OPTIMAL;
  image_ci.usage = VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
  image_ci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
  image_ci.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;

  VkResult res = vkCreateImage(s_vulkan_device, &image_ci, nullptr, &s_vulkan_presentation_image);
  if (res != VK_SUCCESS)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to create presentation image: %d\n", static_cast<int>(res));
    return;
  }

  VkMemoryRequirements mem_req;
  vkGetImageMemoryRequirements(s_vulkan_device, s_vulkan_presentation_image, &mem_req);

  VkPhysicalDeviceMemoryProperties mem_props;
  vkGetPhysicalDeviceMemoryProperties(s_vulkan_physical_device, &mem_props);

  u32 memory_type_index = UINT32_MAX;
  for (u32 i = 0; i < mem_props.memoryTypeCount; i++)
  {
    if ((mem_req.memoryTypeBits & (1u << i)) &&
        (mem_props.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT))
    {
      memory_type_index = i;
      break;
    }
  }
  if (memory_type_index == UINT32_MAX)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] No suitable memory type for presentation image\n");
    vkDestroyImage(s_vulkan_device, s_vulkan_presentation_image, nullptr);
    s_vulkan_presentation_image = VK_NULL_HANDLE;
    return;
  }

  VkMemoryAllocateInfo alloc_info = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
  alloc_info.allocationSize = mem_req.size;
  alloc_info.memoryTypeIndex = memory_type_index;

  res = vkAllocateMemory(s_vulkan_device, &alloc_info, nullptr, &s_vulkan_presentation_memory);
  if (res != VK_SUCCESS)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to allocate presentation image memory: %d\n",
                static_cast<int>(res));
    vkDestroyImage(s_vulkan_device, s_vulkan_presentation_image, nullptr);
    s_vulkan_presentation_image = VK_NULL_HANDLE;
    return;
  }

  vkBindImageMemory(s_vulkan_device, s_vulkan_presentation_image, s_vulkan_presentation_memory, 0);

  VkImageViewCreateInfo view_ci = {VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
  view_ci.image = s_vulkan_presentation_image;
  view_ci.viewType = VK_IMAGE_VIEW_TYPE_2D;
  view_ci.format = VK_FORMAT_B8G8R8A8_UNORM;
  view_ci.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};

  res = vkCreateImageView(s_vulkan_device, &view_ci, nullptr, &s_vulkan_presentation_view);
  if (res != VK_SUCCESS)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] Failed to create presentation image view: %d\n",
                static_cast<int>(res));
    vkFreeMemory(s_vulkan_device, s_vulkan_presentation_memory, nullptr);
    s_vulkan_presentation_memory = VK_NULL_HANDLE;
    vkDestroyImage(s_vulkan_device, s_vulkan_presentation_image, nullptr);
    s_vulkan_presentation_image = VK_NULL_HANDLE;
    return;
  }

  s_vulkan_presentation_width = width;
  s_vulkan_presentation_height = height;

  s_vulkan_retro_image.image_view = s_vulkan_presentation_view;
  s_vulkan_retro_image.image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
  s_vulkan_retro_image.create_info = view_ci;

  LibretroLog(RETRO_LOG_DEBUG, "[GooseStation] Created Vulkan presentation image %ux%u\n", width, height);
}

void LibretroHost::PushVulkanHWVideoFrame()
{
  if (!s_video_refresh_callback || !s_hw_context_valid || !g_gpu_device || !s_vulkan_render_interface)
    return;

  {
    VulkanDevice* vk_dev_for_wait = static_cast<VulkanDevice*>(g_gpu_device.get());
    const u64 current = vk_dev_for_wait->GetCurrentFenceCounter();
    if (current > 1)
      vk_dev_for_wait->WaitForFenceCounter(current - 1);
  }

  const bool has_display = VideoPresenter::HasDisplayTexture();
  GPUTexture* display_texture = has_display ? VideoPresenter::GetDisplayTexture() : nullptr;
  GSVector4i display_rect = has_display ? VideoPresenter::GetDisplayTextureRect() : GSVector4i::zero();
  u32 display_width = has_display ? static_cast<u32>(display_rect.z - display_rect.x) : 0;
  u32 display_height = has_display ? static_cast<u32>(display_rect.w - display_rect.y) : 0;

  if (has_display && display_width > 0 && display_height > 0)
  {
    const auto [crop_top, crop_bottom] = GetFMVCrop(display_width, display_height);
    if (crop_top + crop_bottom > 0)
    {
      display_rect.y += static_cast<s32>(crop_top);
      display_rect.w -= static_cast<s32>(crop_bottom);
      display_height -= (crop_top + crop_bottom);
    }
  }
  else
  {
    display_width = std::max(1u, s_last_geometry_width);
    display_height = std::max(1u, s_last_geometry_height);
    display_texture = nullptr;
  }

  u32 frame_width;
  u32 frame_height;
  const bool presentation_downsampled =
    LimitHWPresentationSize(display_width, display_height, &frame_width, &frame_height);

  EnsureVulkanPresentationImage(frame_width, frame_height);
  if (s_vulkan_presentation_image == VK_NULL_HANDLE)
  {
    s_video_refresh_callback(nullptr, frame_width, frame_height, 0);
    return;
  }

  VulkanDevice* vk_dev = static_cast<VulkanDevice*>(g_gpu_device.get());

  if (vk_dev->InRenderPass())
    vk_dev->EndRenderPass();

  VkCommandBuffer cmd = vk_dev->GetCurrentCommandBuffer();

  {
    VkImageMemoryBarrier barrier = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
    barrier.srcAccessMask = 0;
    barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.image = s_vulkan_presentation_image;
    barrier.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                         0, 0, nullptr, 0, nullptr, 1, &barrier);
  }

  {
    VkClearColorValue clear = {{0.0f, 0.0f, 0.0f, 1.0f}};
    VkImageSubresourceRange range = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    vkCmdClearColorImage(cmd, s_vulkan_presentation_image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, &clear, 1, &range);
  }

  if (display_texture)
  {
    VulkanTexture* vk_tex = static_cast<VulkanTexture*>(display_texture);

    vk_tex->TransitionToLayout(cmd, VulkanTexture::Layout::TransferSrc);
    VkImageBlit blit = {};
    blit.srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
    blit.srcOffsets[0] = {display_rect.x, display_rect.y, 0};
    blit.srcOffsets[1] = {display_rect.z, display_rect.w, 1};
    blit.dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
    blit.dstOffsets[0] = {0, 0, 0};
    blit.dstOffsets[1] = {static_cast<s32>(frame_width), static_cast<s32>(frame_height), 1};

    vkCmdBlitImage(cmd, vk_tex->GetImage(), VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL,
                   s_vulkan_presentation_image, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL,
                   1, &blit, presentation_downsampled ? VK_FILTER_LINEAR : VK_FILTER_NEAREST);

    vk_tex->TransitionToLayout(cmd, VulkanTexture::Layout::ShaderReadOnly);
  }

  {
    VkImageMemoryBarrier barrier = {VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
    barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
    barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.image = s_vulkan_presentation_image;
    barrier.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
    vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                         0, 0, nullptr, 0, nullptr, 1, &barrier);
  }

  s_vulkan_retro_image.image_layout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;

  VkSemaphore sem = VK_NULL_HANDLE;
  VkSemaphoreCreateInfo sci = {VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
  vkCreateSemaphore(s_vulkan_device, &sci, nullptr, &sem);

  s_vulkan_render_interface->set_image(s_vulkan_render_interface->handle, &s_vulkan_retro_image,
                                       1, &sem, VK_QUEUE_FAMILY_IGNORED);

  vk_dev->SubmitCommandBufferAndSignal(sem);
  vk_dev->DeferSemaphoreDestruction(sem);

  s_video_refresh_callback(RETRO_HW_FRAME_BUFFER_VALID, frame_width, frame_height, 0);
}

#endif // ENABLE_VULKAN

void LibretroHost::PushHWVideoFrame()
{
  if (!s_video_refresh_callback || !s_hw_context_valid)
    return;

  if (!g_gpu_device || !s_hw_context_valid)
    return;

  const bool has_display = VideoPresenter::HasDisplayTexture();
  GPUTexture* display_texture = has_display ? VideoPresenter::GetDisplayTexture() : nullptr;
  GSVector4i display_rect = has_display ? VideoPresenter::GetDisplayTextureRect() : GSVector4i::zero();
  u32 display_width = has_display ? static_cast<u32>(display_rect.z - display_rect.x) : 0;
  u32 display_height = has_display ? static_cast<u32>(display_rect.w - display_rect.y) : 0;

  if (has_display && display_width > 0 && display_height > 0)
  {
    const auto [crop_top, crop_bottom] = GetFMVCrop(display_width, display_height);
    if (crop_top + crop_bottom > 0)
    {
      display_rect.y += static_cast<s32>(crop_top);
      display_rect.w -= static_cast<s32>(crop_bottom);
      display_height -= (crop_top + crop_bottom);
    }
  }
  else
  {
    display_width = std::max(1u, s_last_geometry_width);
    display_height = std::max(1u, s_last_geometry_height);
    display_texture = nullptr;
  }

  u32 frame_width;
  u32 frame_height;
  const bool presentation_downsampled =
    LimitHWPresentationSize(display_width, display_height, &frame_width, &frame_height);

  g_gpu_device->FlushCommands();

  const GLuint retroarch_fbo = static_cast<GLuint>(s_hw_render_callback.get_current_framebuffer());

  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, retroarch_fbo);
  glDisable(GL_SCISSOR_TEST);
  glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
  glDisable(GL_BLEND);
  glDisable(GL_DEPTH_TEST);
  glDisable(GL_STENCIL_TEST);
  glDepthMask(GL_FALSE);

  glViewport(0, 0, static_cast<GLsizei>(frame_width), static_cast<GLsizei>(frame_height));
  glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
  glClear(GL_COLOR_BUFFER_BIT);

  if (display_texture && s_display_program != 0)
  {
    OpenGLTexture* gl_display_texture = static_cast<OpenGLTexture*>(display_texture);

    const GLuint src_texture = gl_display_texture->GetGLId();
    const float tex_width = static_cast<float>(display_texture->GetWidth());
    const float tex_height = static_cast<float>(display_texture->GetHeight());

    glViewport(0, 0, static_cast<GLsizei>(frame_width), static_cast<GLsizei>(frame_height));

    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, src_texture);
    glBindSampler(0, presentation_downsampled ? s_display_linear_sampler : s_display_nearest_sampler);

    glUseProgram(s_display_program);
    glUniform4f(s_display_uniform_src_rect,
                static_cast<float>(display_rect.x) / tex_width,
                static_cast<float>(display_rect.y) / tex_height,
                static_cast<float>(display_width) / tex_width,
                static_cast<float>(display_height) / tex_height);

    glBindVertexArray(s_display_vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);

    glBindSampler(0, 0);
  }

  glUseProgram(0);
  glBindVertexArray(0);
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, 0);

  s_video_refresh_callback(RETRO_HW_FRAME_BUFFER_VALID, frame_width, frame_height, 0);
}


namespace Trainer {

static bool s_kb_enable_down = false;   // KP/  enable/disable trainer
static bool s_kb_inseq_down = false;    // KP7  toggle in-sequence mark
static bool s_kb_outseq_down = false;   // KP8  toggle out-of-sequence mark
static bool s_kb_overlay_down = false;  // KP*  toggle report overlay
static bool s_kb_savebest_down = false; // KP0  save best discovered rule
static bool s_kb_saveall_down = false;  // KP.  save ALL candidate rules
static bool s_kb_undo_down = false;     // KP4  undo last mark
static bool s_kb_reset_down = false;    // KP5  reset candidates
static bool s_report_visible = false;

static bool s_pad_hotkeys = false;        // enabled by the core option
static u16 s_pad_prev = 0;                // previous frame's port-0 button bitmask (chord-gated)

void SetPadHotkeys(bool enabled)
{
  s_pad_hotkeys = enabled;
}

static void ShowMessage(const char* text)
{
  if (!s_environment_callback)
    return;
  retro_message msg = {text, 180};
  s_environment_callback(RETRO_ENVIRONMENT_SET_MESSAGE, &msg);
}

static void DrawReport()
{
  if (!s_report_visible || !s_environment_callback || !SkipTrainer::IsEnabled())
    return;
  char buf[256];
  std::snprintf(buf, sizeof(buf), "SKIP TRAINER  [in:%s out:%s]\n%s",
                SkipTrainer::IsWindowMarking() ? "ON" : "-", SkipTrainer::IsNegMarking() ? "ON" : "-",
                SkipTrainer::Report().c_str());

  struct retro_message_ext m = {};
  m.msg = buf;
  m.duration = 500; // short; re-sent every frame keeps it alive and current
  m.priority = 3;
  m.level = RETRO_LOG_INFO;
  m.target = RETRO_MESSAGE_TARGET_OSD;
  m.type = RETRO_MESSAGE_TYPE_STATUS;
  s_environment_callback(RETRO_ENVIRONMENT_SET_MESSAGE_EXT, &m);
}

static void ActToggleEnable()
{
  const bool en = !SkipTrainer::IsEnabled();
  SkipTrainer::SetEnabled(en);
  s_report_visible = en; // surface the live overlay immediately on enable
  ShowMessage(en ? "Skip trainer: ON  (in-seq / out-seq / overlay)" : "Skip trainer: OFF");
}

static void ActToggleInSeq()
{
  if (!SkipTrainer::IsEnabled())
    return;
  const bool w = !SkipTrainer::IsWindowMarking();
  SkipTrainer::SetWindowMarking(w);
  ShowMessage(w ? "in-seq: ON" : "in-seq: OFF");
}

static void ActToggleOutSeq()
{
  if (!SkipTrainer::IsEnabled())
    return;
  const bool w = !SkipTrainer::IsNegMarking();
  SkipTrainer::SetNegMarking(w);
  ShowMessage(w ? "out-seq: ON" : "out-seq: OFF");
}

static void ActToggleOverlay()
{
  if (!SkipTrainer::IsEnabled())
    return;
  s_report_visible = !s_report_visible;
  ShowMessage(s_report_visible ? "Trainer report: ON" : "Trainer report: OFF");
}

static void ActSaveBest()
{
  if (!SkipTrainer::IsEnabled())
    return;
  if (SkipTrainer::CommitBestRule())
  {
    LibretroHost::PushCoreOptions(); // the rule is now live; surface its per-rule toggle
    ShowMessage("Saved best skip rule (now active)");
  }
  else
  {
    ShowMessage("No candidate to save yet");
  }
}

static void ActSaveAll()
{
  if (!SkipTrainer::IsEnabled())
    return;
  const u32 n = SkipTrainer::CommitAllRules();
  if (n > 0)
  {
    LibretroHost::PushCoreOptions(); // the rules are now live; surface their per-rule toggles
    char buf[64];
    std::snprintf(buf, sizeof(buf), "Saved %u candidate rule(s) (now active)", n);
    ShowMessage(buf);
  }
  else
  {
    ShowMessage("No candidates to save");
  }
}

static void ActReset()
{
  if (!SkipTrainer::IsEnabled())
    return;
  SkipTrainer::ResetCandidates();
  ShowMessage("Trainer reset (candidates cleared)");
}

static void ActUndo()
{
  if (!SkipTrainer::IsEnabled())
    return;
  ShowMessage(SkipTrainer::UndoLastWindow() ? "Undid last mark" : "Nothing to undo");
}

static void KeyboardEvent(bool down, unsigned keycode, uint32_t /*character*/, uint16_t /*key_modifiers*/)
{
  if (keycode == RETROK_KP_DIVIDE)
  {
    if (down && !s_kb_enable_down)
      ActToggleEnable();
    s_kb_enable_down = down;
  }
  else if (keycode == RETROK_KP7)
  {
    if (down && !s_kb_inseq_down)
      ActToggleInSeq();
    s_kb_inseq_down = down;
  }
  else if (keycode == RETROK_KP8)
  {
    if (down && !s_kb_outseq_down)
      ActToggleOutSeq();
    s_kb_outseq_down = down;
  }
  else if (keycode == RETROK_KP_MULTIPLY)
  {
    if (down && !s_kb_overlay_down)
      ActToggleOverlay();
    s_kb_overlay_down = down;
  }
  else if (keycode == RETROK_KP0)
  {
    if (down && !s_kb_savebest_down)
      ActSaveBest();
    s_kb_savebest_down = down;
  }
  else if (keycode == RETROK_KP_PERIOD)
  {
    if (down && !s_kb_saveall_down)
      ActSaveAll();
    s_kb_saveall_down = down;
  }
  else if (keycode == RETROK_KP4)
  {
    if (down && !s_kb_undo_down)
      ActUndo();
    s_kb_undo_down = down;
  }
  else if (keycode == RETROK_KP5)
  {
    if (down && !s_kb_reset_down)
      ActReset();
    s_kb_reset_down = down;
  }
}

static void PollController()
{
  if (!s_pad_hotkeys || !SkipEngine::IsEnabled() || !s_input_state_callback)
  {
    s_pad_prev = 0;
    return;
  }

  const auto pressed = [](unsigned id) -> bool {
    return s_input_state_callback(0, RETRO_DEVICE_JOYPAD, 0, id) != 0;
  };

  if (!pressed(RETRO_DEVICE_ID_JOYPAD_SELECT))
  {
    s_pad_prev = 0;
    return;
  }

  struct Bind { unsigned id; void (*act)(); };
  static const Bind binds[] = {
    {RETRO_DEVICE_ID_JOYPAD_R3, &ActToggleEnable},
    {RETRO_DEVICE_ID_JOYPAD_B, &ActToggleInSeq},   // Cross
    {RETRO_DEVICE_ID_JOYPAD_A, &ActToggleOutSeq},  // Circle
    {RETRO_DEVICE_ID_JOYPAD_L, &ActToggleOverlay},
    {RETRO_DEVICE_ID_JOYPAD_R2, &ActSaveBest},
    {RETRO_DEVICE_ID_JOYPAD_R, &ActSaveAll},
    {RETRO_DEVICE_ID_JOYPAD_L2, &ActUndo},
    {RETRO_DEVICE_ID_JOYPAD_L3, &ActReset},
  };

  u16 now = 0;
  for (const Bind& b : binds)
  {
    if (pressed(b.id))
    {
      now |= static_cast<u16>(1u << b.id);
      if (!(s_pad_prev & (1u << b.id))) // rising edge
        b.act();
    }
  }
  s_pad_prev = now;
}

} // namespace Trainer

RETRO_API void retro_set_environment(retro_environment_t cb)
{
  s_environment_callback = cb;

  bool support_no_game = true;
  cb(RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME, &support_no_game);

  static const retro_subsystem_rom_info exe_disc_roms[] = {
    {"Disc Image", "cue|bin|img|mdf|chd|pbp|iso|m3u", true, true, true, nullptr, 0},
    {"Boot Executable", "exe|psexe|ps-exe|psx|cpe|elf", true, true, true, nullptr, 0},
  };
  static retro_subsystem_info subsystems[] = {
    {"PlayStation Disc with Boot Executable", "exedisc", exe_disc_roms, 2, LibretroHost::EXE_DISC_SUBSYSTEM_ID},
    {},
  };
  cb(RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO, subsystems);

  retro_log_callback log_cb;
  if (cb(RETRO_ENVIRONMENT_GET_LOG_INTERFACE, &log_cb))
    s_log_callback = log_cb.log;

  LibretroHost::s_supports_input_bitmasks = cb(RETRO_ENVIRONMENT_GET_INPUT_BITMASKS, nullptr);

  retro_keyboard_callback trainer_kb = {&Trainer::KeyboardEvent};
  cb(RETRO_ENVIRONMENT_SET_KEYBOARD_CALLBACK, &trainer_kb);

  LibretroHost::SetControllerInfo();

  static retro_core_option_v2_category s_option_categories[] = {
    {"system", "System", "Console region, CPU, and emulation behavior."},
    {"bios", "BIOS", "BIOS image selection and boot behavior."},
    {"video", "Video", "GPU renderer, resolution, filtering, and enhancements."},
    {"pgxp", "PGXP", "Precision geometry transform pipeline settings."},
    {"display", "Display", "Aspect ratio, cropping, and display adjustments."},
    {"audio", "Audio", "Audio output settings."},
    {"input", "Input", "Controller type selection and per-controller settings."},
    {"memory_cards", "Memory Cards", "Memory card type per slot and per-game vs shared card behavior."},
    {"cdrom", "CD-ROM", "CD-ROM emulation behavior and speed settings."},
    {"texture_replacements", "Texture Replacements", "Texture replacement, dumping, and caching."},
    {"hacks", "Hacks", "Emulation timing hacks and compatibility tweaks."},
    {"skip", "Skip Engine / Trainer", "Automatic loading/animation skipping and the in-game skip-rule trainer."},
    {"advanced", "Advanced", "GPU backend feature toggles, logging, and debug aids."},
    {nullptr, nullptr, nullptr},
  };

  static retro_core_option_v2_definition s_option_definitions[] = {

    {
      "goosestation_region", "Console Region", "Region",
      "Auto-detect from disc or force a specific region.",
      nullptr, "system",
      {{"Auto", "Auto-Detect"}, {"NTSC-J", "NTSC-J (Japan)"}, {"NTSC-U", "NTSC-U (North America)"}, {"PAL", "PAL (Europe)"}, {nullptr, nullptr}},
      "Auto"
    },
    {
      "goosestation_bios_path_ntsc_j", "BIOS Image (NTSC-J)", "BIOS (JP)",
      "Select a BIOS image for the NTSC-J (Japan) region. BIOS files should be placed in the frontend's system directory. SCPH-5500 is the recommended BIOS for this region. PSX-XBOO is a region-free alternative.",
      nullptr, "bios",
      {{"auto", "Auto-Detect"}, {"PSX-XBOO.ROM", "PSX-XBOO (nocash)"}, {"scph5500.bin", "SCPH-5500"}, {"scph1001.bin", "SCPH-1001"}, {"ps1_rom.bin", "ps1_rom.bin"}, {"psxonpsp660.bin", "psxonpsp660.bin"}, {nullptr, nullptr}},
      "auto"
    },
    {
      "goosestation_bios_path_ntsc_u", "BIOS Image (NTSC-U)", "BIOS (US)",
      "Select a BIOS image for the NTSC-U (North America) region. BIOS files should be placed in the frontend's system directory. SCPH-5501 is the recommended BIOS for this region. PSX-XBOO is a region-free alternative.",
      nullptr, "bios",
      {{"auto", "Auto-Detect"}, {"PSX-XBOO.ROM", "PSX-XBOO (nocash)"}, {"scph5501.bin", "SCPH-5501"}, {"scph1001.bin", "SCPH-1001"}, {"ps1_rom.bin", "ps1_rom.bin"}, {"psxonpsp660.bin", "psxonpsp660.bin"}, {nullptr, nullptr}},
      "auto"
    },
    {
      "goosestation_bios_path_pal", "BIOS Image (PAL)", "BIOS (EU)",
      "Select a BIOS image for the PAL (Europe) region. BIOS files should be placed in the frontend's system directory. SCPH-5502 is the recommended BIOS for this region. PSX-XBOO is a region-free alternative.",
      nullptr, "bios",
      {{"auto", "Auto-Detect"}, {"PSX-XBOO.ROM", "PSX-XBOO (nocash)"}, {"scph5502.bin", "SCPH-5502"}, {"scph1001.bin", "SCPH-1001"}, {"ps1_rom.bin", "ps1_rom.bin"}, {"psxonpsp660.bin", "psxonpsp660.bin"}, {nullptr, nullptr}},
      "auto"
    },
    {
      "goosestation_bios_fast_boot", "Fast Boot", "Fast Boot",
      "Patches the BIOS to skip the boot animation and go straight to the game. Safe to enable. Not supported by all BIOS images (e.g. PSX-XBOO, OpenBIOS).",
      nullptr, "bios",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_bios_fast_forward_boot", "Fast Forward Boot", "FF Boot",
      "Fast-forward through the early loading process when fast booting, saving time. Results may vary between games.",
      nullptr, "bios",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_bios_tty_logging", "BIOS TTY Logging", "TTY Logging",
      "Logs BIOS calls to printf(). Not all games contain debugging messages.",
      nullptr, "bios",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cpu_execution_mode", "CPU Execution Mode", "Execution Mode",
      "Determines how the emulated CPU executes instructions.",
      nullptr, "system",
      {{"Recompiler", "Recompiler"}, {"CachedInterpreter", "Cached Interpreter"}, {"Interpreter", "Interpreter"}, {nullptr, nullptr}},
      "Recompiler"
    },
    {
      "goosestation_cpu_overclock", "CPU Overclock", "Overclock",
      "Overclock or underclock the emulated CPU. May improve or break games.",
      nullptr, "system",
      {{"10", "10% (Underclock)"}, {"15", "15% (Underclock)"}, {"20", "20% (Underclock)"}, {"25", "25% (Underclock)"}, {"30", "30% (Underclock)"}, {"35", "35% (Underclock)"}, {"40", "40% (Underclock)"}, {"45", "45% (Underclock)"}, {"50", "50% (Underclock)"}, {"60", "60% (Underclock)"}, {"70", "70% (Underclock)"}, {"75", "75% (Underclock)"}, {"80", "80% (Underclock)"}, {"90", "90% (Underclock)"}, {"100", "100% (Default)"}, {"110", "110%"}, {"125", "125%"}, {"133", "133%"}, {"150", "150%"}, {"175", "175%"}, {"200", "200%"}, {"225", "225%"}, {"250", "250%"}, {"275", "275%"}, {"300", "300%"}, {"350", "350%"}, {"400", "400%"}, {"450", "450%"}, {"500", "500%"}, {"550", "550%"}, {"600", "600%"}, {"650", "650%"}, {"700", "700%"}, {"750", "750%"}, {"800", "800%"}, {"850", "850%"}, {"900", "900%"}, {"950", "950%"}, {"1000", "1000%"}, {"1050", "1050%"}, {"1100", "1100%"}, {"1150", "1150%"}, {"1200", "1200%"}, {"1250", "1250%"}, {"1300", "1300%"}, {"1350", "1350%"}, {"1400", "1400%"}, {"1450", "1450%"}, {"1500", "1500%"}, {"1550", "1550%"}, {"1600", "1600%"}, {"1650", "1650%"}, {"1700", "1700%"}, {"1750", "1750%"}, {"1800", "1800%"}, {"1850", "1850%"}, {"1900", "1900%"}, {"1950", "1950%"}, {"2000", "2000%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_cpu_recompiler_memory_exceptions", "Recompiler Memory Exceptions", "Memory Exceptions",
      "Enables alignment and bus exceptions. Not needed for any known games.",
      nullptr, "system",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cpu_recompiler_block_linking", "Recompiler Block Linking", "Block Linking",
      "Performance enhancement - jumps directly between blocks instead of returning to the dispatcher.",
      nullptr, "system",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_cpu_recompiler_icache", "Recompiler ICache", "ICache",
      "Simulates stalls in the recompilers when the emulated CPU would have to fetch instructions into its cache. Makes games run closer to their console framerate, at a small cost to performance.",
      nullptr, "system",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cpu_fastmem_mode", "CPU Fastmem Mode", "Fastmem",
      "Avoids calls to C++ code, significantly speeding up the recompiler.",
      nullptr, "system",
      {{"MMap", "MMap (Fastest)"}, {"LUT", "LUT (Compatible)"}, {"Disabled", "Disabled (Safest)"}, {nullptr, nullptr}},
      "MMap"
    },
    {
      "goosestation_8mb_ram", "Enable 8MB RAM (Restart)", "8MB RAM",
      "Enables an additional 6MB of RAM to obtain a total of 2+6 = 8MB, usually present on dev consoles. Required by some homebrew and demos that use a larger heap size.",
      nullptr, "system",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_internal_runahead", "Internal Run-Ahead (Latency)", "Internal Run-Ahead",
      "Core's own run-ahead: re-simulates only when input changes (RetroArch's re-simulates every "
      "frame). Use INSTEAD of RetroArch's Run-Ahead — turn the frontend's Run-Ahead OFF. Disabled by "
      "default.",
      nullptr, "system",
      {{"Disabled", "Disabled"}, {"1", "1 Frame"}, {"2", "2 Frames"}, {"3", "3 Frames"}, {"4", "4 Frames"},
       {"5", "5 Frames"}, {nullptr, nullptr}},
      "Disabled"
    },
    {
      "goosestation_internal_runahead_analog", "Internal Run-Ahead for Analog", "Run-Ahead Analog",
      "Also reduce latency for analog-stick input. Off by default because a moving stick re-simulates "
      "every frame (like RetroArch's run-ahead).",
      nullptr, "system",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_skip_engine", "Skip Engine", "Skip Engine",
      "Automatically fast-forward through loading screens and transition animations using per-game skip rules. Disabled by default.",
      nullptr, "skip",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_skip_trainer_controller", "Skip Trainer Controller Hotkeys", "Trainer Pad Hotkeys",
      "Lets a game controller drive the in-game skip-rule trainer (for devices with no keyboard). "
      "Hold SELECT on Player 1, then: R3=enable, Cross=mark in-seq, Circle=mark out-seq, "
      "L1=overlay, R2=save best rule, R1=save all rules, L2=undo, L3=reset. Disabled by default.",
      nullptr, "skip",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_skip_cd_loads", "Skip CD Loading", "Skip CD Loads",
      "Fast-forwards through pure CD-ROM data loads (no input, no CD audio/FMV, screen not "
      "rendering a scene) by running the skipped frames hidden, complementing the CD-ROM Read/Seek "
      "Speedup options for loads they can't accelerate. Game-agnostic, no per-game rule needed. "
      "Disabled by default.",
      nullptr, "skip",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_skip_cd_load_niceness", "CD Skip Sensitivity", "CD Skip Sensitivity",
      "Controls how aggressively CD loads are skipped. Lower values stop sooner when the screen "
      "shows activity (drawn primitive count). 0 = always skip, regardless of what's on screen. "
      "Only used when Skip CD Loading is enabled. Default 1.",
      nullptr, "skip",
      {{"0", "0 (Aggressive)"}, {"1", "1 (Default)"}, {"2", "2"}, {"4", "4"},
       {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"},
       {nullptr, nullptr}},
      "1"
    },
    {
      "goosestation_skip_memory_card", "Skip Memory Card Access", "Memcard Skip",
      "Skips through the slow memory card save/load wait when no input is being given. "
      "Game-agnostic, no per-game rule needed. Disabled by default.",
      nullptr, "skip",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_skip_notifications", "Skip Notifications", "Skip Notifications",
      "Show an on-screen message when a skip happens (per-game rules and the CD/memory card "
      "skips). Turn off for silent skipping.",
      nullptr, "skip",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_apply_compatibility_settings", "Apply Compatibility Settings", "Compat Settings",
      "Automatically apply per-game compatibility fixes from the database.",
      nullptr, "system",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_disable_all_enhancements", "Disable All Enhancements", "No Enhancements",
      "Temporarily disable all enhancements (resolution scale, texture filtering, PGXP, etc.).",
      nullptr, "system",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_load_devices_from_save_states", "Load Devices From Save States", "Devices from States",
      "Load controller and memory card configuration from save states.",
      nullptr, "system",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_renderer", "GPU Renderer (Restart)", "Renderer",
      "Selects the backend to use for rendering the console/game visuals. Changing this requires restarting the core.",
      nullptr, "video",
      {{"Software", "Software"}, {"OpenGL", "OpenGL"},
#ifdef ENABLE_VULKAN
       {"Vulkan", "Vulkan"},
#endif
#ifdef __SWITCH__
       {"Deko3D", "Deko3D"},
#endif
       {nullptr, nullptr}},
      "Software"
    },
    {
      "goosestation_resolution_scale", "Internal Resolution Scale", "Resolution Scale",
      "Setting this beyond 1x will enhance the resolution of rendered 3D polygons and lines. Only applies to hardware renderers.",
      nullptr, "video",
      #ifdef __SWITCH__
	      {{"1", "1x (Native)"}, {"2", "2x"}, {"3", "3x"}, {"4", "4x"}, {"5", "5x"}, {"6", "6x"}, {"7", "7x"}, {"8", "8x"}, {nullptr, nullptr}}
      #else
	      {{"1", "1x (Native)"}, {"2", "2x"}, {"3", "3x"}, {"4", "4x"}, {"5", "5x"}, {"6", "6x"}, {"7", "7x"}, {"8", "8x"}, {"9", "9x"}, {"10", "10x"}, {"11", "11x"}, {"12", "12x"}, {"13", "13x"}, {"14", "14x"}, {"15", "15x"}, {"16", "16x"}, {"18", "18x"}, {"20", "20x"}, {"24", "24x"}, {"28", "28x"}, {"32", "32x"}, {nullptr, nullptr}}
      #endif
      ,"1"
    },
    {
      "goosestation_gpu_multisamples", "Multisample Antialiasing", "MSAA",
      "Uses multi-sampled anti-aliasing when rendering 3D polygons. Can improve visuals with a lower performance requirement compared to upscaling, but often introduces rendering errors. Hardware renderers only.",
      nullptr, "video",
      {{"1", "Disabled"}, {"2", "2x MSAA"}, {"4", "4x MSAA"}, {"8", "8x MSAA"},
#ifndef __SWITCH__
       {"16", "16x MSAA"},
#endif
       {nullptr, nullptr}},
      "1"
    },
    {
      "goosestation_texture_filter", "Texture Filtering", "Texture Filter",
      "Smooths out the blockiness of magnified textures on 3D objects by using filtering. Will have a greater effect on higher resolution scales.",
      nullptr, "video",
      {{"Nearest", "Nearest (Default)"}, {"Bilinear", "Bilinear"}, {"BilinearBinAlpha", "Bilinear (No Edge Blending)"}, {"JINC2", "JINC2"}, {"JINC2BinAlpha", "JINC2 (No Edge Blending)"}, {"xBR", "xBR"}, {"xBRBinAlpha", "xBR (No Edge Blending)"}, {"Scale2x", "Scale2x"}, {"Scale3x", "Scale3x"}, {"MMPX", "MMPX"}, {"MMPXEnhanced", "MMPX Enhanced"}, {nullptr, nullptr}},
      "Nearest"
    },
    {
      "goosestation_sprite_texture_filter", "Sprite Texture Filtering", "Sprite Filter",
      "Smooths out the blockiness of magnified textures on 2D objects by using filtering. This filter only applies to sprites and other 2D elements, such as the HUD.",
      nullptr, "video",
      {{"Nearest", "Nearest (Default)"}, {"Bilinear", "Bilinear"}, {"BilinearBinAlpha", "Bilinear (No Edge Blending)"}, {"JINC2", "JINC2"}, {"JINC2BinAlpha", "JINC2 (No Edge Blending)"}, {"xBR", "xBR"}, {"xBRBinAlpha", "xBR (No Edge Blending)"}, {"Scale2x", "Scale2x"}, {"Scale3x", "Scale3x"}, {"MMPX", "MMPX"}, {"MMPXEnhanced", "MMPX Enhanced"}, {nullptr, nullptr}},
      "Nearest"
    },
    {
      "goosestation_dithering_mode", "Dithering Mode", "Dithering",
      "Controls how dithering is applied in the emulated GPU. True Color disables dithering and produces the nicest looking gradients.",
      nullptr, "video",
      {{"TrueColor", "True Color (No Dithering)"}, {"TrueColorFull", "True Color (Full Precision)"}, {"Unscaled", "Unscaled (Authentic)"}, {"UnscaledShaderBlend", "Unscaled (Shader Blend)"}, {"Scaled", "Scaled"}, {"ScaledShaderBlend", "Scaled (Shader Blend)"}, {nullptr, nullptr}},
      "TrueColor"
    },
    {
      "goosestation_deinterlacing", "Deinterlacing Mode", "Deinterlacing",
      "Determines which algorithm is used to convert interlaced frames to progressive for display on your system. Progressive rendering provides the best quality output, but some games require interlaced rendering.",
      nullptr, "video",
      {{"Progressive", "Progressive"}, {"Adaptive", "Adaptive"}, {"Weave", "Weave"}, {"Blend", "Blend"}, {"Disabled", "Disabled"}, {nullptr, nullptr}},
      "Progressive"
    },
    {
      "goosestation_gpu_scaled_interlacing", "Scaled Interlacing", "Scaled Interlace",
      "Scales line skipping in interlaced rendering to the internal resolution, making it less noticeable. Usually safe to enable.",
      nullptr, "video",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_gpu_line_detect_mode", "Line Detection Mode", "Line Detect",
      "Attempts to detect one pixel high/wide lines that rely on non-upscaled rasterization behavior, filling in gaps introduced by upscaling.",
      nullptr, "video",
      {{"Disabled", "Disabled"}, {"Quads", "Quads"}, {"BasicTriangles", "Basic Triangles"}, {"AggressiveTriangles", "Aggressive Triangles"}, {nullptr, nullptr}},
      "Disabled"
    },
    {
      "goosestation_gpu_downsample_mode", "Downsampling Mode", "Downsample",
      "Downsamples the rendered image prior to displaying it. Can improve overall image quality in mixed 2D/3D games, but should be disabled for pure 3D games.",
      nullptr, "video",
      {{"Disabled", "Disabled"}, {"Box", "Box Filter"}, {"Adaptive", "Adaptive"}, {nullptr, nullptr}},
      "Disabled"
    },
    {
      "goosestation_gpu_downsample_scale", "Downsample Scale", "DS Scale",
      "Selects the resolution scale that will be applied to the final image. 1x will downsample to the original console resolution.",
      nullptr, "video",
      {{"1", "1x (Native)"}, {"2", "2x"}, {"3", "3x"}, {"4", "4x"}, {"5", "5x"}, {"6", "6x"}, {"7", "7x"}, {"8", "8x"}, {"10", "10x"}, {"12", "12x"}, {"16", "16x"}, {"24", "24x"}, {"32", "32x"}, {nullptr, nullptr}},
      "1"
    },
    {
      "goosestation_gpu_wireframe_mode", "Wireframe Mode", "Wireframe",
      "Overlays or replaces normal triangle drawing with a wireframe/line view.",
      nullptr, "video",
      {{"Disabled", "Disabled"}, {"OverlayWireframe", "Overlay"}, {"OnlyWireframe", "Only Wireframe"}, {nullptr, nullptr}},
      "Disabled"
    },
    {
      "goosestation_gpu_force_video_timing", "Force Video Timing", "Force Timing",
      "Utilizes the chosen frame timing regardless of the active region. Can be used to force PAL games to run at 60Hz or NTSC games to run at 50Hz. For most games with speed tied to framerate, this will result in the game running faster or slower. The 'x2' modes double the video clock only, giving a 100Hz/120Hz refresh with unchanged audio pitch and CD-ROM speed; games with speed tied to framerate run at double speed, and a CPU overclock of at least 200% is needed to keep up. Intended for homebrew and hacks.",
      nullptr, "video",
      {{"Disabled", "Disabled (Auto)"}, {"NTSC", "NTSC (60Hz)"}, {"PAL", "PAL (50Hz)"}, {"Autox2", "Auto x2 (100/120Hz)"}, {"NTSCx2", "NTSC x2 (120Hz)"}, {"PALx2", "PAL x2 (100Hz)"}, {nullptr, nullptr}},
      "Disabled"
    },
    {
      "goosestation_chroma_smoothing", "24-Bit Chroma Smoothing", "Chroma Smoothing",
      "Smooths out blockyness between colour transitions in 24-bit content, usually FMVs.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_widescreen_hack", "Widescreen Hack", "Widescreen",
      "Increases the field of view from 4:3 to the chosen display aspect ratio in 3D games.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_per_sample_shading", "Per-Sample Shading", "Per-Sample",
      "Shade each MSAA sample independently. Improves quality with MSAA but is more demanding.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_force_round_texcoords", "Force Round Texture Coordinates", "Round TexCoords",
      "Rounds texture coordinates instead of flooring when upscaling. Can fix misaligned textures in some games, but break others, and is incompatible with texture filtering.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_modulation_crop", "Modulation Crop", "Mod Crop",
      "Crops vertex colours to 5:5:5 before modulating with the texture colour, which typically results in more visible banding. This is a characteristic of the old GPUs found in early model consoles.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_texture_cache", "Texture Cache", "Tex Cache",
      "Enables caching of guest textures, required for texture replacement.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_software_readbacks", "Software Renderer for Readbacks", "SW Readbacks",
      "Runs the software renderer in parallel for VRAM readbacks. On some systems, this may result in greater performance when using graphical enhancements with the hardware renderer.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_software_memory_states", "Software Renderer for Save States", "SW Save States",
      "Runs the software renderer in parallel so that rewind/run-ahead memory save states capture accurate VRAM. Costs performance, but avoids graphical corruption when restoring states with a hardware renderer.",
      nullptr, "video",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_pgxp_enable", "PGXP Geometry Correction", "PGXP",
      "Reduces \"wobbly\" polygons and \"warping\" textures that are common in PS1 games. May not be compatible with all games. Hardware renderers only.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_culling", "PGXP Culling Correction", "Culling",
      "Increases the precision of polygon culling, reducing the number of holes in geometry.",
      nullptr, "pgxp",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_pgxp_texture_correction", "PGXP Texture Correction", "Texture Correction",
      "Uses perspective-correct interpolation for texture coordinates, straightening out warped textures.",
      nullptr, "pgxp",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_pgxp_color_correction", "PGXP Color Correction", "Color Correction",
      "Uses perspective-correct interpolation for colors, which can improve visuals in some games.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_depth_buffer", "PGXP Depth Buffer", "Depth Buffer",
      "Attempts to reduce polygon Z-fighting by testing pixels against the depth values from PGXP. Low compatibility, but can work well in some games. Other games may need a threshold adjustment.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_vertex_cache", "PGXP Vertex Cache", "Vertex Cache",
      "Uses screen-space vertex positions to obtain precise positions, instead of tracking memory accesses. Can provide PGXP compatibility for some games that are not compatible with the CPU mode.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_cpu", "PGXP CPU Mode", "CPU Mode",
      "Uses PGXP for all instructions, not just memory operations.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_preserve_proj_fp", "PGXP Preserve Projection Precision", "Preserve Proj FP",
      "Adds additional precision to PGXP data post-projection. May improve visuals in some games.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_tolerance", "PGXP Geometry Tolerance", "Tolerance",
      "Discards precise geometry when it is found to be offset past the specified threshold. This can help with games that have glitches when PGXP is enabled.",
      nullptr, "pgxp",
      {{"-1.0", "Automatic"}, {"0.5", "0.5"}, {"1.0", "1.0"}, {"2.0", "2.0"}, {"4.0", "4.0"}, {"8.0", "8.0"}, {"16.0", "16.0"}, {nullptr, nullptr}},
      "-1.0"
    },
    {
      "goosestation_pgxp_disable_2d", "PGXP Disable on 2D Polygons", "Disable 2D",
      "Uses native resolution coordinates for 2D polygons, instead of precise coordinates. Can fix misaligned UI in some games, but otherwise should be left disabled.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_transparent_depth", "PGXP Transparent Depth Test", "Transparent Depth",
      "Enables depth testing for semi-transparent polygons. Usually these include shadows, and tend to clip through the ground when depth testing is enabled.",
      nullptr, "pgxp",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pgxp_depth_clear_threshold", "PGXP Depth Clear Threshold", "Depth Threshold",
      "Determines the increase in depth that will result in the depth buffer being cleared. Can help with Z-fighting in some games.",
      nullptr, "pgxp",
      {{"0", "0"}, {"300", "300"}, {"500", "500"}, {"1000", "1000"}, {"1024", "1024"}, {"2048", "2048"}, {"4096", "4096 (Default)"}, {"8192", "8192"}, {"16384", "16384"}, {"32768", "32768"}, {"65535", "65535 (Max)"}, {nullptr, nullptr}},
      "4096"
    },

    {
      "goosestation_crop_mode", "Display Crop Mode", "Crop Mode",
      "Determines how much of the area typically not visible on a consumer TV set to crop/hide.",
      nullptr, "display",
      {{"None", "None (Full Image)"}, {"Overscan", "Overscan Area Only"}, {"OverscanUncorrected", "Overscan (Uncorrected)"}, {"Borders", "All Borders"}, {"BordersUncorrected", "All Borders (Uncorrected)"}, {nullptr, nullptr}},
      "Overscan"
    },
    {
      "goosestation_aspect_ratio", "Aspect Ratio", "Aspect Ratio",
      "Display aspect ratio. Auto uses the game's native ratio.",
      nullptr, "display",
      {{"Auto (Game Native)", "Auto (Game Native)"}, {"4:3", "4:3"}, {"16:9", "16:9"}, {"16:10", "16:10"}, {"19:9", "19:9"}, {"20:9", "20:9"}, {"21:9", "21:9"}, {"32:9", "32:9"}, {"2:1", "2:1"}, {"1:1", "1:1"}, {"5:4", "5:4"}, {"3:2", "3:2"}, {"PAR 1:1", "Pixel Aspect 1:1"}, {nullptr, nullptr}},
      "Auto (Game Native)"
    },
    {
      "goosestation_display_force_4_3_for_24bit", "FMV Aspect Ratio (24-Bit)", "FMV Aspect",
      "Controls the aspect ratio of 24-bit content, usually FMVs. 'Default' follows the display aspect ratio. 'Fit (4:3)' shows the 4:3 frame scaled to fit without distortion. 'Fit (16:9 crop)' crops the baked-in letterbox bars of 16:9 content stored in a 4:3 frame (e.g. RE2, WipEout XL) and presents it as 16:9.",
      nullptr, "display",
      {{"false", "Default"}, {"true", "Fit (4:3)"}, {"zoom_16_9", "Fit (16:9 crop)"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_display_rotation", "Display Rotation", "Rotation",
      "Determines the rotation of the simulated TV screen.",
      nullptr, "display",
      {{"Normal", "Normal (0\xc2\xb0)"}, {"Rotate90", "90\xc2\xb0"}, {"Rotate180", "180\xc2\xb0"}, {"Rotate270", "270\xc2\xb0"}, {nullptr, nullptr}},
      "Normal"
    },
    {
      "goosestation_display_active_start_offset", "Active Start Offset", "Start Offset",
      "Pixel offset for the left edge of the active display area.",
      nullptr, "display",
      {{"-256", "-256"}, {"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"-16", "-16"}, {"-8", "-8"}, {"-4", "-4"}, {"0", "0 (Default)"}, {"4", "4"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"256", "256"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_display_active_end_offset", "Active End Offset", "End Offset",
      "Pixel offset for the right edge of the active display area.",
      nullptr, "display",
      {{"-256", "-256"}, {"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"-16", "-16"}, {"-8", "-8"}, {"-4", "-4"}, {"0", "0 (Default)"}, {"4", "4"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"256", "256"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_display_line_start_offset", "Line Start Offset", "Line Start",
      "Scanline offset for the top of the display.",
      nullptr, "display",
      {{"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"-16", "-16"}, {"-8", "-8"}, {"-4", "-4"}, {"-2", "-2"}, {"0", "0 (Default)"}, {"2", "2"}, {"4", "4"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"127", "127"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_display_line_end_offset", "Line End Offset", "Line End",
      "Scanline offset for the bottom of the display.",
      nullptr, "display",
      {{"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"-16", "-16"}, {"-8", "-8"}, {"-4", "-4"}, {"-2", "-2"}, {"0", "0 (Default)"}, {"2", "2"}, {"4", "4"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"127", "127"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_display_internal_fps", "Internal FPS Counter", "Internal FPS",
      "Shows how often the game itself is flipping its display buffer, i.e. the rate it is actually rendering at, which is not the same as the frontend's frame rate. Measured in emulated console time, so fast-forward, run-ahead and the skip engine don't distort it. 'Detailed' also shows the console refresh rate. 'Graph' adds a rolling strip of the last few seconds, where a full-height bar is the console refresh rate (needs a frontend font with block glyphs).",
      nullptr, "display",
      {{"false", "Disabled"}, {"true", "Enabled"}, {"detailed", "Enabled (with refresh rate)"}, {"graph", "Enabled (with graph)"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_audio_output_volume", "Output Volume", "Volume",
      "Audio output volume (0-100%).",
      nullptr, "audio",
      {{"0", "0% (Mute)"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"35", "35%"}, {"40", "40%"}, {"45", "45%"}, {"50", "50%"}, {"55", "55%"}, {"60", "60%"}, {"65", "65%"}, {"70", "70%"}, {"75", "75%"}, {"80", "80%"}, {"85", "85%"}, {"90", "90%"}, {"95", "95%"}, {"100", "100% (Default)"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_audio_fast_forward_volume", "Fast Forward Volume", "FF Volume",
      "Audio volume during fast-forward (0-100%).",
      nullptr, "audio",
      {{"0", "0% (Mute)"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"35", "35%"}, {"40", "40%"}, {"45", "45%"}, {"50", "50%"}, {"55", "55%"}, {"60", "60%"}, {"65", "65%"}, {"70", "70%"}, {"75", "75%"}, {"80", "80%"}, {"85", "85%"}, {"90", "90%"}, {"95", "95%"}, {"100", "100% (Default)"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_audio_output_muted", "Mute Audio", "Mute",
      "Mute all audio output.",
      nullptr, "audio",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_controller_1_type", "Port 1 Controller Type", "Port 1 Type",
      "Controller type for port 1.",
      nullptr, "input",
      {{"AnalogController", "DualShock (Analog)"}, {"DigitalController", "Digital Pad"}, {"AnalogJoystick", "Analog Joystick"}, {"NeGcon", "NeGcon"}, {"NeGconRumble", "NeGcon (Rumble)"}, {"GunCon", "GunCon"}, {"Justifier", "Justifier"}, {"PlayStationMouse", "PlayStation Mouse"}, {"DDGoController", "DD Go! Controller"}, {"JogCon", "JogCon"}, {"None", "None"}, {nullptr, nullptr}},
      "AnalogController"
    },
    {
      "goosestation_controller_2_type", "Port 2 Controller Type", "Port 2 Type",
      "Controller type for port 2.",
      nullptr, "input",
      {{"None", "None"}, {"AnalogController", "DualShock (Analog)"}, {"DigitalController", "Digital Pad"}, {"AnalogJoystick", "Analog Joystick"}, {"NeGcon", "NeGcon"}, {"NeGconRumble", "NeGcon (Rumble)"}, {"GunCon", "GunCon"}, {"Justifier", "Justifier"}, {"PlayStationMouse", "PlayStation Mouse"}, {"DDGoController", "DD Go! Controller"}, {"JogCon", "JogCon"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_multitap", "Multitap Mode", "Multitap",
      "Enables multitap adapter for additional controller ports.",
      nullptr, "input",
      {{"Disabled", "Disabled"}, {"Port1Only", "Port 1 Only"}, {"Port2Only", "Port 2 Only"}, {"BothPorts", "Both Ports"}, {nullptr, nullptr}},
      "Disabled"
    },
    {
      "goosestation_memory_card_1_type", "Memory Card 1 Type", "Card 1 Type",
      "Type of memory card in slot 1.",
      nullptr, "memory_cards",
      {{"PerGameTitle", "Per-Game (Title)"}, {"PerGame", "Per-Game (Serial)"}, {"PerGameFileTitle", "Per-Game (File Title)"}, {"Shared", "Shared"}, {"NonPersistent", "Non-Persistent"}, {"None", "None"}, {nullptr, nullptr}},
      "PerGameTitle"
    },
    {
      "goosestation_memory_card_2_type", "Memory Card 2 Type", "Card 2 Type",
      "Type of memory card in slot 2.",
      nullptr, "memory_cards",
      {{"None", "None"}, {"PerGameTitle", "Per-Game (Title)"}, {"PerGame", "Per-Game (Serial)"}, {"PerGameFileTitle", "Per-Game (File Title)"}, {"Shared", "Shared"}, {"NonPersistent", "Non-Persistent"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_memory_card_use_playlist_title", "Use Playlist Title for Memory Cards", "Playlist Title",
      "When playing a multi-disc game and using per-game (title) memory cards, a single memory card will be used for all discs. If disabled, a separate card will be used for each disc.",
      nullptr, "memory_cards",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },

    {
      "goosestation_analog_toggle_combo", "Analog Mode Toggle Combo", "Analog Combo",
      "Button combo to toggle between digital and analog mode on DualShock controllers.",
      nullptr, "input",
      {{"disabled", "Disabled"}, {"l1+r1+select", "L1 + R1 + Select"}, {"l1+r1+start", "L1 + R1 + Start"}, {"l1+r1+l3", "L1 + R1 + L3"}, {"l1+r1+r3", "L1 + R1 + R3"}, {"l2+r2+select", "L2 + R2 + Select"}, {"l2+r2+start", "L2 + R2 + Start"}, {"l2+r2+l3", "L2 + R2 + L3"}, {"l2+r2+r3", "L2 + R2 + R3"}, {"l3+r3", "L3 + R3"}, {nullptr, nullptr}},
      "disabled"
    },
    {
      "goosestation_analog_force_on_reset", "Force Analog on Reset", "Force Analog",
      "Forces the DualShock controller into analog mode when the game resets. Most games expect analog mode.",
      nullptr, "input",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_analog_enabled", "Analog Enabled (Live)", "Analog Enabled",
      "Current DualShock analog mode — shows the live state and lets you flip it from the menu (an "
      "alternative to the toggle combo). Unlike Force Analog on Reset, this is the runtime mode, not a "
      "boot setting.",
      nullptr, "input",
      {{"Enabled", "Enabled"}, {"Disabled", "Disabled"}, {nullptr, nullptr}},
      "Enabled"
    },
    {
      "goosestation_analog_dpad_in_digital", "D-Pad on Left Stick in Digital Mode", "D-Pad on Stick",
      "Allows the left analog stick to control the D-Pad when the controller is in digital mode.",
      nullptr, "input",
      {{"true", "Enabled"}, {"false", "Disabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_analog_shoulder_buttons", "Right Stick to Shoulder Buttons", "R-Stick Shoulders",
      "Maps the right analog stick to shoulder buttons (L1/R1).",
      nullptr, "input",
      {{"0", "Never"}, {"1", "Digital Mode Only"}, {"2", "Always"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_analog_trigger_buttons", "Right Stick to Trigger Buttons", "R-Stick Triggers",
      "Maps the right analog stick to trigger buttons (L2/R2).",
      nullptr, "input",
      {{"0", "Never"}, {"1", "Digital Mode Only"}, {"2", "Always"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_dualshock_deadzone", "Analog Stick Deadzone", "Stick Deadzone",
      "Sets the analog stick deadzone, i.e. the fraction of the stick movement which will be ignored.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"35", "35%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_dualshock_sensitivity", "Analog Stick Sensitivity", "Stick Sensitivity",
      "Sets the analog stick axis scaling factor. 130-140% recommended for modern controllers (DualShock 4, Xbox).",
      nullptr, "input",
      {{"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"130", "130%"}, {"133", "133%"}, {"140", "140%"}, {"150", "150%"}, {"160", "160%"}, {"170", "170%"}, {"180", "180%"}, {"190", "190%"}, {"200", "200%"}, {nullptr, nullptr}},
      "133"
    },
    {
      "goosestation_dualshock_button_deadzone", "Button/Trigger Deadzone", "Trigger Deadzone",
      "Sets the deadzone for activating buttons/triggers via analog input.",
      nullptr, "input",
      {{"1", "1%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "25"
    },
    {
      "goosestation_dualshock_invert_left", "Invert Left Stick", "Invert L-Stick",
      "Inverts the direction of the left analog stick.",
      nullptr, "input",
      {{"0", "Not Inverted"}, {"1", "Invert Left/Right"}, {"2", "Invert Up/Down"}, {"3", "Invert Both"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_dualshock_invert_right", "Invert Right Stick", "Invert R-Stick",
      "Inverts the direction of the right analog stick.",
      nullptr, "input",
      {{"0", "Not Inverted"}, {"1", "Invert Left/Right"}, {"2", "Invert Up/Down"}, {"3", "Invert Both"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_dualshock_vibration_large", "Large Motor Vibration Bias", "Large Vibration",
      "Bias value for the large vibration motor. Increase if vibration feels too weak.",
      nullptr, "input",
      {{"-255", "-255"}, {"-192", "-192"}, {"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"0", "0"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"192", "192"}, {"255", "255"}, {nullptr, nullptr}},
      "8"
    },
    {
      "goosestation_dualshock_vibration_small", "Small Motor Vibration Bias", "Small Vibration",
      "Bias value for the small vibration motor. Increase if vibration feels too weak.",
      nullptr, "input",
      {{"-255", "-255"}, {"-192", "-192"}, {"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"0", "0"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"192", "192"}, {"255", "255"}, {nullptr, nullptr}},
      "8"
    },

    {
      "goosestation_analogjoystick_deadzone", "Analog Stick Deadzone", "Stick Deadzone",
      "Sets the analog stick deadzone, i.e. the fraction of the stick movement which will be ignored.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"35", "35%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_analogjoystick_sensitivity", "Analog Stick Sensitivity", "Stick Sensitivity",
      "Sets the analog stick axis scaling factor. 130-140% recommended for modern controllers (DualShock 4, Xbox).",
      nullptr, "input",
      {{"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"130", "130%"}, {"133", "133%"}, {"140", "140%"}, {"150", "150%"}, {"160", "160%"}, {"170", "170%"}, {"180", "180%"}, {"190", "190%"}, {"200", "200%"}, {nullptr, nullptr}},
      "133"
    },
    {
      "goosestation_analogjoystick_invert_left", "Invert Left Stick", "Invert L-Stick",
      "Inverts the direction of the left analog stick.",
      nullptr, "input",
      {{"0", "Not Inverted"}, {"1", "Invert Left/Right"}, {"2", "Invert Up/Down"}, {"3", "Invert Both"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_analogjoystick_invert_right", "Invert Right Stick", "Invert R-Stick",
      "Inverts the direction of the right analog stick.",
      nullptr, "input",
      {{"0", "Not Inverted"}, {"1", "Invert Left/Right"}, {"2", "Invert Up/Down"}, {"3", "Invert Both"}, {nullptr, nullptr}},
      "0"
    },

    {
      "goosestation_negcon_steering_deadzone", "Steering Deadzone", "Steering DZ",
      "Sets the deadzone for the steering (twist) axis.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"95", "95%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_steering_saturation", "Steering Saturation", "Steering Sat",
      "Sets the saturation for the steering (twist) axis.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"20", "20%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_steering_linearity", "Steering Linearity", "Steering Lin",
      "Sets the linearity curve for the steering axis. 0 = linear, positive = more center precision, negative = more edge precision. NeGcon only (not Rumble).",
      nullptr, "input",
      {{"-200", "-2.00"}, {"-150", "-1.50"}, {"-100", "-1.00"}, {"-50", "-0.50"}, {"0", "0 (Linear)"}, {"50", "0.50"}, {"100", "1.00"}, {"150", "1.50"}, {"200", "2.00"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_steering_scaling", "Steering Scaling", "Steering Scale",
      "Multiplier applied to the steering axis output. NeGcon only (not Rumble).",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"25", "25%"}, {"50", "50%"}, {"75", "75%"}, {"100", "100%"}, {"125", "125%"}, {"150", "150%"}, {"200", "200%"}, {"300", "300%"}, {"500", "500%"}, {"750", "750%"}, {"1000", "1000%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_i_deadzone", "I Button Deadzone", "I DZ",
      "Sets the deadzone for the I analog button. NeGcon only (not Rumble).",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"95", "95%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_i_saturation", "I Button Saturation", "I Sat",
      "Sets the saturation for the I analog button.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"20", "20%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_i_linearity", "I Button Linearity", "I Lin",
      "Sets the linearity curve for the I analog button.",
      nullptr, "input",
      {{"-200", "-2.00"}, {"-100", "-1.00"}, {"0", "0 (Linear)"}, {"100", "1.00"}, {"200", "2.00"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_i_scaling", "I Button Scaling", "I Scale",
      "Multiplier applied to the I analog button output.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"25", "25%"}, {"50", "50%"}, {"75", "75%"}, {"100", "100%"}, {"125", "125%"}, {"150", "150%"}, {"200", "200%"}, {"300", "300%"}, {"500", "500%"}, {"750", "750%"}, {"1000", "1000%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_ii_deadzone", "II Button Deadzone", "II DZ",
      "Sets the deadzone for the II analog button.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"95", "95%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_ii_saturation", "II Button Saturation", "II Sat",
      "Sets the saturation for the II analog button.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"20", "20%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_ii_linearity", "II Button Linearity", "II Lin",
      "Sets the linearity curve for the II analog button.",
      nullptr, "input",
      {{"-200", "-2.00"}, {"-100", "-1.00"}, {"0", "0 (Linear)"}, {"100", "1.00"}, {"200", "2.00"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_ii_scaling", "II Button Scaling", "II Scale",
      "Multiplier applied to the II analog button output.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"25", "25%"}, {"50", "50%"}, {"75", "75%"}, {"100", "100%"}, {"125", "125%"}, {"150", "150%"}, {"200", "200%"}, {"300", "300%"}, {"500", "500%"}, {"750", "750%"}, {"1000", "1000%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_l_deadzone", "Left Trigger Deadzone", "L DZ",
      "Sets the deadzone for the left trigger.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"95", "95%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_l_saturation", "Left Trigger Saturation", "L Sat",
      "Sets the saturation for the left trigger.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"20", "20%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negcon_l_linearity", "Left Trigger Linearity", "L Lin",
      "Sets the linearity curve for the left trigger.",
      nullptr, "input",
      {{"-200", "-2.00"}, {"-100", "-1.00"}, {"0", "0 (Linear)"}, {"100", "1.00"}, {"200", "2.00"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_negcon_l_scaling", "Left Trigger Scaling", "L Scale",
      "Multiplier applied to the left trigger output.",
      nullptr, "input",
      {{"1", "1%"}, {"10", "10%"}, {"25", "25%"}, {"50", "50%"}, {"75", "75%"}, {"100", "100%"}, {"125", "125%"}, {"150", "150%"}, {"200", "200%"}, {"300", "300%"}, {"500", "500%"}, {"750", "750%"}, {"1000", "1000%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negconrumble_steering_deadzone", "Steering Deadzone", "Steering DZ",
      "Sets the deadzone for the steering (twist) axis.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"95", "95%"}, {nullptr, nullptr}},
      "10"
    },
    {
      "goosestation_negconrumble_steering_sensitivity", "Steering Sensitivity", "Steering Sens",
      "Sets the sensitivity multiplier for the steering (twist) axis.",
      nullptr, "input",
      {{"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"130", "130%"}, {"140", "140%"}, {"150", "150%"}, {"200", "200%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_negconrumble_vibration_large", "Large Motor Vibration Bias", "Large Vibration",
      "Bias value for the large vibration motor. Increase if vibration feels too weak.",
      nullptr, "input",
      {{"-255", "-255"}, {"-192", "-192"}, {"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"0", "0"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"192", "192"}, {"255", "255"}, {nullptr, nullptr}},
      "8"
    },
    {
      "goosestation_negconrumble_vibration_small", "Small Motor Vibration Bias", "Small Vibration",
      "Bias value for the small vibration motor. Increase if vibration feels too weak.",
      nullptr, "input",
      {{"-255", "-255"}, {"-192", "-192"}, {"-128", "-128"}, {"-64", "-64"}, {"-32", "-32"}, {"0", "0"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"192", "192"}, {"255", "255"}, {nullptr, nullptr}},
      "8"
    },

    {
      "goosestation_guncon_x_scale", "GunCon: X Scale", "GunCon X Scale",
      "Scales GunCon X coordinates relative to the center of the screen. Adjust if the cursor drifts left/right.",
      nullptr, "input",
      {{"1", "1%"}, {"25", "25%"}, {"50", "50%"}, {"75", "75%"}, {"80", "80%"}, {"85", "85%"}, {"90", "90%"}, {"95", "95%"}, {"100", "100%"}, {"105", "105%"}, {"110", "110%"}, {"115", "115%"}, {"120", "120%"}, {"130", "130%"}, {"150", "150%"}, {"175", "175%"}, {"200", "200%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_guncon_line_offset", "GunCon: Line Offset", "GunCon V-Offset",
      "Vertical offset applied to GunCon position. Adjust if shots consistently land above/below the target.",
      nullptr, "input",
      {{"-128", "-128"}, {"-96", "-96"}, {"-64", "-64"}, {"-48", "-48"}, {"-32", "-32"}, {"-20", "-20"}, {"-15", "-15"}, {"-10", "-10"}, {"-5", "-5"}, {"0", "0"}, {"5", "5"}, {"10", "10"}, {"15", "15"}, {"20", "20"}, {"32", "32"}, {"48", "48"}, {"64", "64"}, {"96", "96"}, {"127", "127"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_guncon_tick_offset", "GunCon: Tick Offset", "GunCon H-Offset",
      "Horizontal offset applied to GunCon position. Adjust if shots consistently land left/right of the target.",
      nullptr, "input",
      {{"-1000", "-1000"}, {"-750", "-750"}, {"-500", "-500"}, {"-350", "-350"}, {"-200", "-200"}, {"-100", "-100"}, {"-50", "-50"}, {"0", "0"}, {"50", "50"}, {"100", "100"}, {"140", "140"}, {"200", "200"}, {"300", "300"}, {"500", "500"}, {"750", "750"}, {"1000", "1000"}, {nullptr, nullptr}},
      "140"
    },
    {
      "goosestation_guncon_left_click", "GunCon: Left Click", "GunCon L-Click",
      "GunCon action assigned to the left mouse button.",
      nullptr, "input",
      {{"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"A", "Button A"}, {"B", "Button B"}, {"None", "None"}, {nullptr, nullptr}},
      "Trigger"
    },
    {
      "goosestation_guncon_right_click", "GunCon: Right Click", "GunCon R-Click",
      "GunCon action assigned to the right mouse button.",
      nullptr, "input",
      {{"A", "Button A"}, {"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"B", "Button B"}, {"None", "None"}, {nullptr, nullptr}},
      "A"
    },
    {
      "goosestation_guncon_middle_click", "GunCon: Middle Click", "GunCon M-Click",
      "GunCon action assigned to the middle mouse button.",
      nullptr, "input",
      {{"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"A", "Button A"}, {"B", "Button B"}, {"None", "None"}, {nullptr, nullptr}},
      "ShootOffscreen"
    },
    {
      "goosestation_guncon_button4_click", "GunCon: Button 4", "GunCon Btn4",
      "GunCon action assigned to mouse button 4 (side button; availability depends on the input driver).",
      nullptr, "input",
      {{"None", "None"}, {"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"A", "Button A"}, {"B", "Button B"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_guncon_button5_click", "GunCon: Button 5", "GunCon Btn5",
      "GunCon action assigned to mouse button 5 (side button; availability depends on the input driver).",
      nullptr, "input",
      {{"None", "None"}, {"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"A", "Button A"}, {"B", "Button B"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_guncon_wheelup_click", "GunCon: Wheel Up", "GunCon WhlUp",
      "GunCon action assigned to a wheel-up notch (momentary; best for Shoot Offscreen).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"A", "Button A"}, {"B", "Button B"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_guncon_wheeldown_click", "GunCon: Wheel Down", "GunCon WhlDn",
      "GunCon action assigned to a wheel-down notch (momentary; best for Shoot Offscreen).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"A", "Button A"}, {"B", "Button B"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_guncon_hwheelup_click", "GunCon: H-Wheel Up", "GunCon HWhlUp",
      "GunCon action assigned to a horizontal-wheel-up notch (momentary; rarely reported by input drivers).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"A", "Button A"}, {"B", "Button B"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_guncon_hwheeldown_click", "GunCon: H-Wheel Down", "GunCon HWhlDn",
      "GunCon action assigned to a horizontal-wheel-down notch (momentary; rarely reported by input drivers).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"A", "Button A"}, {"B", "Button B"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_x_scale", "Justifier: X Scale", "Justifier X Scale",
      "Scales Justifier X coordinates relative to the center of the screen.",
      nullptr, "input",
      {{"1", "1%"}, {"25", "25%"}, {"50", "50%"}, {"75", "75%"}, {"80", "80%"}, {"85", "85%"}, {"90", "90%"}, {"95", "95%"}, {"100", "100%"}, {"105", "105%"}, {"110", "110%"}, {"115", "115%"}, {"120", "120%"}, {"130", "130%"}, {"150", "150%"}, {"175", "175%"}, {"200", "200%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_justifier_first_line", "Justifier: Line Start Offset", "Just. V-Start",
      "Vertical offset for the first scanline the Justifier can trigger on.",
      nullptr, "input",
      {{"-128", "-128"}, {"-96", "-96"}, {"-64", "-64"}, {"-48", "-48"}, {"-30", "-30"}, {"-20", "-20"}, {"-14", "-14"}, {"-10", "-10"}, {"-5", "-5"}, {"0", "0"}, {"5", "5"}, {"10", "10"}, {"20", "20"}, {"32", "32"}, {"64", "64"}, {"127", "127"}, {nullptr, nullptr}},
      "-14"
    },
    {
      "goosestation_justifier_last_line", "Justifier: Line End Offset", "Just. V-End",
      "Vertical offset for the last scanline the Justifier can trigger on.",
      nullptr, "input",
      {{"-128", "-128"}, {"-96", "-96"}, {"-64", "-64"}, {"-48", "-48"}, {"-32", "-32"}, {"-20", "-20"}, {"-15", "-15"}, {"-10", "-10"}, {"-8", "-8"}, {"-5", "-5"}, {"0", "0"}, {"5", "5"}, {"10", "10"}, {"20", "20"}, {"32", "32"}, {"64", "64"}, {"127", "127"}, {nullptr, nullptr}},
      "-8"
    },
    {
      "goosestation_justifier_tick_offset", "Justifier: Tick Offset", "Just. H-Offset",
      "Horizontal offset applied to Justifier position.",
      nullptr, "input",
      {{"-1000", "-1000"}, {"-750", "-750"}, {"-500", "-500"}, {"-350", "-350"}, {"-200", "-200"}, {"-100", "-100"}, {"-50", "-50"}, {"0", "0"}, {"50", "50"}, {"100", "100"}, {"200", "200"}, {"300", "300"}, {"500", "500"}, {"750", "750"}, {"1000", "1000"}, {nullptr, nullptr}},
      "50"
    },
    {
      "goosestation_justifier_oob_frames", "Justifier: Off-Screen Out-of-Bounds Frames", "Just. OOB",
      "Frames the Justifier is pointed out-of-bounds for an off-screen shot.",
      nullptr, "input",
      {{"0", "0"}, {"1", "1"}, {"3", "3"}, {"5", "5"}, {"8", "8"}, {"10", "10"}, {"15", "15"}, {"20", "20"}, {"30", "30"}, {"40", "40"}, {"60", "60"}, {"80", "80"}, {nullptr, nullptr}},
      "5"
    },
    {
      "goosestation_justifier_trigger_frames", "Justifier: Off-Screen Trigger Frames", "Just. Trigger",
      "Frames the trigger is held for an off-screen shot.",
      nullptr, "input",
      {{"0", "0"}, {"1", "1"}, {"3", "3"}, {"5", "5"}, {"8", "8"}, {"10", "10"}, {"15", "15"}, {"20", "20"}, {"30", "30"}, {"40", "40"}, {"60", "60"}, {"80", "80"}, {nullptr, nullptr}},
      "5"
    },
    {
      "goosestation_justifier_release_frames", "Justifier: Off-Screen Release Frames", "Just. Release",
      "Frames the Justifier is pointed out-of-bounds after the trigger is released, for an off-screen shot.",
      nullptr, "input",
      {{"0", "0"}, {"1", "1"}, {"3", "3"}, {"5", "5"}, {"8", "8"}, {"10", "10"}, {"15", "15"}, {"20", "20"}, {"30", "30"}, {"40", "40"}, {"60", "60"}, {"80", "80"}, {nullptr, nullptr}},
      "5"
    },
    {
      "goosestation_justifier_left_click", "Justifier: Left Click", "Just. L-Click",
      "Justifier action assigned to the left mouse button.",
      nullptr, "input",
      {{"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Start", "Start"}, {"Back", "Back"}, {"None", "None"}, {nullptr, nullptr}},
      "Trigger"
    },
    {
      "goosestation_justifier_right_click", "Justifier: Right Click", "Just. R-Click",
      "Justifier action assigned to the right mouse button.",
      nullptr, "input",
      {{"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"Start", "Start"}, {"Back", "Back"}, {"None", "None"}, {nullptr, nullptr}},
      "ShootOffscreen"
    },
    {
      "goosestation_justifier_middle_click", "Justifier: Middle Click", "Just. M-Click",
      "Justifier action assigned to the middle mouse button.",
      nullptr, "input",
      {{"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"Start", "Start"}, {"Back", "Back"}, {"None", "None"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_button4_click", "Justifier: Button 4", "Just. Btn4",
      "Justifier action assigned to mouse button 4 (side button; availability depends on the input driver).",
      nullptr, "input",
      {{"None", "None"}, {"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Start", "Start"}, {"Back", "Back"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_button5_click", "Justifier: Button 5", "Just. Btn5",
      "Justifier action assigned to mouse button 5 (side button; availability depends on the input driver).",
      nullptr, "input",
      {{"None", "None"}, {"Trigger", "Trigger"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Start", "Start"}, {"Back", "Back"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_wheelup_click", "Justifier: Wheel Up", "Just. WhlUp",
      "Justifier action assigned to a wheel-up notch (momentary; best for Shoot Offscreen).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"Start", "Start"}, {"Back", "Back"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_wheeldown_click", "Justifier: Wheel Down", "Just. WhlDn",
      "Justifier action assigned to a wheel-down notch (momentary; best for Shoot Offscreen).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"Start", "Start"}, {"Back", "Back"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_hwheelup_click", "Justifier: H-Wheel Up", "Just. HWhlUp",
      "Justifier action assigned to a horizontal-wheel-up notch (momentary; rarely reported by input drivers).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"Start", "Start"}, {"Back", "Back"}, {nullptr, nullptr}},
      "None"
    },
    {
      "goosestation_justifier_hwheeldown_click", "Justifier: H-Wheel Down", "Just. HWhlDn",
      "Justifier action assigned to a horizontal-wheel-down notch (momentary; rarely reported by input drivers).",
      nullptr, "input",
      {{"None", "None"}, {"ShootOffscreen", "Shoot Offscreen (Reload)"}, {"Trigger", "Trigger"}, {"Start", "Start"}, {"Back", "Back"}, {nullptr, nullptr}},
      "None"
    },

    {
      "goosestation_mouse_sensitivity_x", "Horizontal Sensitivity", "H-Sensitivity",
      "Adjusts the horizontal correspondence between physical and virtual mouse movement. 100% matches the original hardware.",
      nullptr, "input",
      {{"1", "1%"}, {"5", "5%"}, {"10", "10%"}, {"20", "20%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"130", "130%"}, {"140", "140%"}, {"150", "150%"}, {"160", "160%"}, {"170", "170%"}, {"180", "180%"}, {"190", "190%"}, {"200", "200%"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_mouse_sensitivity_y", "Vertical Sensitivity", "V-Sensitivity",
      "Adjusts the vertical correspondence between physical and virtual mouse movement. 100% matches the original hardware.",
      nullptr, "input",
      {{"1", "1%"}, {"5", "5%"}, {"10", "10%"}, {"20", "20%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"130", "130%"}, {"140", "140%"}, {"150", "150%"}, {"160", "160%"}, {"170", "170%"}, {"180", "180%"}, {"190", "190%"}, {"200", "200%"}, {nullptr, nullptr}},
      "100"
    },

    {
      "goosestation_jogcon_deadzone", "Analog Stick Deadzone", "Stick Deadzone",
      "Sets the deadzone for analog stick input on the JogCon.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_jogcon_sensitivity", "Analog Stick Sensitivity", "Stick Sensitivity",
      "Sets the sensitivity multiplier for analog stick input on the JogCon.",
      nullptr, "input",
      {{"50", "50%"}, {"75", "75%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"125", "125%"}, {"133", "133%"}, {"140", "140%"}, {"150", "150%"}, {"175", "175%"}, {"200", "200%"}, {nullptr, nullptr}},
      "133"
    },
    {
      "goosestation_jogcon_button_deadzone", "Button/Trigger Deadzone", "Trigger Deadzone",
      "Sets the deadzone for analog face buttons on the JogCon.",
      nullptr, "input",
      {{"1", "1%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "25"
    },
    {
      "goosestation_jogcon_steering_deadzone", "Steering Hold Deadzone", "Steering DZ",
      "Sets the deadzone for holding the JogCon wheel at the current position without triggering an effect.",
      nullptr, "input",
      {{"1", "1%"}, {"3", "3%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"40", "40%"}, {"60", "60%"}, {"80", "80%"}, {"100", "100%"}, {nullptr, nullptr}},
      "3"
    },

    {
      "goosestation_ddgo_deadzone", "Analog Stick Deadzone", "Stick Deadzone",
      "Sets the deadzone for analog stick input on the DD Go controller.",
      nullptr, "input",
      {{"0", "0%"}, {"5", "5%"}, {"10", "10%"}, {"15", "15%"}, {"20", "20%"}, {"25", "25%"}, {"30", "30%"}, {"40", "40%"}, {"50", "50%"}, {"60", "60%"}, {"70", "70%"}, {"80", "80%"}, {"90", "90%"}, {"100", "100%"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_ddgo_sensitivity", "Analog Stick Sensitivity", "Stick Sensitivity",
      "Sets the sensitivity multiplier for analog stick input on the DD Go controller.",
      nullptr, "input",
      {{"50", "50%"}, {"75", "75%"}, {"100", "100%"}, {"110", "110%"}, {"120", "120%"}, {"125", "125%"}, {"133", "133%"}, {"140", "140%"}, {"150", "150%"}, {"175", "175%"}, {"200", "200%"}, {nullptr, nullptr}},
      "133"
    },
    {
      "goosestation_ddgo_power_transition", "Power Transition Frames", "Power Trans.",
      "Frames the DD Go controller reports a transitioning state when changing power level.",
      nullptr, "input",
      {{"0", "0"}, {"5", "5"}, {"10", "10"}, {"15", "15"}, {"20", "20"}, {"30", "30"}, {"40", "40"}, {"60", "60"}, {"80", "80"}, {"120", "120"}, {"180", "180"}, {"255", "255"}, {nullptr, nullptr}},
      "10"
    },
    {
      "goosestation_ddgo_brake_transition", "Brake Transition Frames", "Brake Trans.",
      "Frames the DD Go controller reports a transitioning state when changing brake level.",
      nullptr, "input",
      {{"0", "0"}, {"5", "5"}, {"10", "10"}, {"15", "15"}, {"20", "20"}, {"30", "30"}, {"40", "40"}, {"60", "60"}, {"80", "80"}, {"120", "120"}, {"180", "180"}, {"255", "255"}, {nullptr, nullptr}},
      "10"
    },

    {
      "goosestation_cd_read_speedup", "CD-ROM Read Speedup", "Read Speedup",
      "Speeds up CD-ROM reads by the specified factor. Only applies to double-speed reads, and is ignored when audio is playing. May improve loading speeds in some games, and break others.",
      nullptr, "cdrom",
      {{"1", "1x (Default)"}, {"2", "2x"}, {"3", "3x"}, {"4", "4x"}, {"5", "5x"}, {"6", "6x"}, {"7", "7x"}, {"8", "8x"}, {"10", "10x"}, {"14", "14x"}, {"20", "20x"}, {"0", "Maximum (Instant)"}, {nullptr, nullptr}},
      "1"
    },
    {
      "goosestation_cd_seek_speedup", "CD-ROM Seek Speedup", "Seek Speedup",
      "Reduces the simulated time for the CD-ROM sled to move to different areas of the disc. Can improve loading times, but may crash games which do not expect the CD-ROM to operate faster.",
      nullptr, "cdrom",
      {{"1", "1x (Default)"}, {"2", "2x"}, {"3", "3x"}, {"5", "5x"}, {"7", "7x"}, {"10", "10x"}, {"0", "Maximum (Instant)"}, {nullptr, nullptr}},
      "1"
    },
    {
      "goosestation_cdrom_region_check", "CD-ROM Region Check", "Region Check",
      "Simulates the region check present in original, unmodified consoles.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cdrom_subq_skew", "CD-ROM SubQ Skew", "SubQ Skew",
      "Enable SubQ skew emulation. Improves timing accuracy for some games.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cdrom_load_image_to_ram", "Preload Image to RAM", "Preload RAM",
      "Loads the game image into RAM. Useful for network paths that may become unreliable during gameplay. In some cases also eliminates stutter when games initiate audio track playback.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cdrom_load_image_patches", "Apply Image Patches (Restart)", "Image Patches",
      "Automatically applies patches to disc images when they are present in the same directory. Currently only PPF patches are supported.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cdrom_mute_cd_audio", "Mute CD Audio", "Mute CD",
      "Mute CD-DA audio tracks. Game sound effects and music from the SPU are unaffected.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cdrom_readahead_sectors", "Readahead Sectors", "Readahead",
      "Number of sectors to read ahead. Higher values may reduce stuttering.",
      nullptr, "cdrom",
      {{"0", "0 (Disabled)"}, {"1", "1"}, {"2", "2"}, {"4", "4"}, {"8", "8 (Default)"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {nullptr, nullptr}},
      "8"
    },
    {
      "goosestation_cdrom_mechacon_version", "Mechacon Version", "Mechacon",
      "CD-ROM controller version to emulate. Affects copy protection behavior.",
      nullptr, "cdrom",
      {{"VC0A", "VC0A (SCPH-1000/DTL-H1000)"}, {"VC0B", "VC0B (SCPH-1001)"}, {"VC1A", "VC1A (SCPH-3000, Default)"}, {"VC1B", "VC1B (SCPH-3500)"}, {"VD1", "VD1 (DTL-H1001)"}, {"VC2", "VC2 (SCPH-5000)"}, {"VC1", "VC1 (SCPH-5500)"}, {"VC2J", "VC2J (SCPH-5500)"}, {"VC2A", "VC2A (SCPH-5501/5503)"}, {"VC2B", "VC2B (SCPH-5502)"}, {"VC3A", "VC3A (SCPH-7000)"}, {"VC3B", "VC3B (SCPH-7001)"}, {"VC3C", "VC3C (SCPH-7002)"}, {nullptr, nullptr}},
      "VC1A"
    },
    {
      "goosestation_cdrom_disable_speedup_on_mdec", "Disable Speedup on MDEC", "No FMV Speedup",
      "Disable CD-ROM read speedup during MDEC (FMV) playback to prevent stuttering.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_cdrom_ignore_host_subcode", "Ignore Drive Subcode", "Ignore Subcode",
      "Ignores the subchannel provided by the drive when using physical discs, instead always generating subchannel data. Won't work with libcrypt protected games, but can improve read reliability on some drives.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_cdrom_max_read_speedup_cycles", "Maximum Read Speedup Cycles", "Max Read Cycles",
      "Sets the minimum delay in cycles for the 'Maximum' read speedup level. Higher values are slower/safer.",
      nullptr, "cdrom",
      {{"1", "1"}, {"1000", "1000"}, {"5000", "5000"}, {"10000", "10000"}, {"30000", "30000 (Default)"}, {"100000", "100000"}, {"250000", "250000"}, {"500000", "500000"}, {"1000000", "1000000"}, {nullptr, nullptr}},
      "30000"
    },
    {
      "goosestation_cdrom_max_seek_speedup_cycles", "Maximum Seek Speedup Cycles", "Max Seek Cycles",
      "Sets the minimum delay in cycles for the 'Maximum' seek speedup level. Higher values are slower/safer.",
      nullptr, "cdrom",
      {{"1", "1"}, {"1000", "1000"}, {"5000", "5000"}, {"10000", "10000"}, {"30000", "30000 (Default)"}, {"100000", "100000"}, {"250000", "250000"}, {"500000", "500000"}, {"1000000", "1000000"}, {nullptr, nullptr}},
      "30000"
    },
    {
      "goosestation_cdrom_allow_booting_without_sbi", "Allow Booting Without SBI", "No SBI",
      "Allows booting to continue even without a required SBI file. Games with missing SBI files may not run correctly.",
      nullptr, "cdrom",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_texture_replacement_enable", "Enable Texture Replacements", "Tex Replace",
      "Load replacement textures from the textures directory. Requires texture cache.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_vram_write_replacement_enable", "Enable VRAM Write Replacements", "VRAM Replace",
      "Load VRAM write replacement textures. Works without texture cache.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_replacement_preload", "Preload Replacement Textures", "Preload",
      "Load all replacement textures into memory at startup. Uses more RAM but prevents stutter.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_replacement_always_track", "Always Track Uploads", "Track Uploads",
      "Always track texture uploads even when replacements are not active. Required for dumping.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_dump_enable", "Dump Textures", "Dump Textures",
      "Dump textures to the dump directory for creating texture packs.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_vram_write_dump_enable", "Dump VRAM Writes", "Dump VRAM",
      "Dump VRAM writes to the dump directory for creating texture packs.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_replacement_linear_filter", "Replacement Scale Linear Filter", "Scale Filter",
      "Use linear filtering when scaling replacement textures to match resolution.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_dump_texture_pages", "Dump Texture Pages", "Dump Pages",
      "Dump full 256x256 texture pages instead of individual textures.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_dump_full_texture_pages", "Dump Full Texture Pages", "Dump Full Pages",
      "Include unused regions when dumping texture pages.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_dump_force_alpha", "Dump Texture Force Alpha", "Force Alpha",
      "Force alpha channel to fully opaque when dumping textures.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_vram_write_dump_force_alpha", "VRAM Write Dump Force Alpha", "VRAM Force Alpha",
      "Force alpha channel to fully opaque when dumping VRAM writes.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_texture_dump_replaced", "Dump Replaced Textures", "Dump Replaced",
      "Re-dump textures that already have replacements. Useful for debugging texture packs.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_texture_dump_c16", "Dump C16 Textures", "Dump C16",
      "Dump textures in C16 format instead of PNG.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_reduce_palette_range", "Reduce Palette Range", "Palette Range",
      "Reduce palette matching range for texture replacements. Improves matching accuracy.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "true"
    },
    {
      "goosestation_texture_convert_copies_to_writes", "Convert Copies to Writes", "Copies→Writes",
      "Treat VRAM copies as writes for texture replacement. Some games need this.",
      nullptr, "texture_replacements",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_texture_max_hash_cache_entries", "Max Hash Cache Entries", "Hash Cache Entries",
      "Maximum number of hashed guest textures kept in the texture cache. Raise for games that thrash the cache.",
      nullptr, "texture_replacements",
      {{"256", "256"}, {"512", "512"}, {"1200", "1200 (Default)"}, {"2048", "2048"}, {"4096", "4096"}, {"8192", "8192"}, {"16384", "16384"}, {nullptr, nullptr}},
      "1200"
    },
    {
      "goosestation_texture_max_hash_cache_vram_mb", "Max Hash Cache VRAM (MB)", "Hash Cache VRAM",
      "VRAM budget for the guest texture hash cache.",
      nullptr, "texture_replacements",
      {{"128", "128 MB"}, {"256", "256 MB"}, {"512", "512 MB"}, {"1024", "1024 MB"}, {"2048", "2048 MB (Default)"}, {"4096", "4096 MB"}, {"8192", "8192 MB"}, {nullptr, nullptr}},
      "2048"
    },
    {
      "goosestation_texture_max_replacement_cache_vram_mb", "Max Replacement Cache VRAM (MB)", "Replace Cache VRAM",
      "VRAM budget for decoded replacement textures.",
      nullptr, "texture_replacements",
      {{"64", "64 MB"}, {"128", "128 MB"}, {"256", "256 MB"}, {"512", "512 MB (Default)"}, {"1024", "1024 MB"}, {"2048", "2048 MB"}, {"4096", "4096 MB"}, {nullptr, nullptr}},
      "512"
    },
    {
      "goosestation_texture_max_vram_write_splits", "Max VRAM Write Splits", "VRAM Write Splits",
      "Number of times a VRAM write can be split before it is no longer tracked for replacement. Needed for games that overwrite texture data in pieces, e.g. Gran Turismo.",
      nullptr, "texture_replacements",
      {{"0", "0 (Default)"}, {"1", "1"}, {"2", "2"}, {"4", "4"}, {"8", "8"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_texture_max_vram_write_coalesce_width", "Max VRAM Write Coalesce Width", "Coalesce Width",
      "Maximum width of an incoming VRAM write that will be merged with the write to its left.",
      nullptr, "texture_replacements",
      {{"0", "0 (Default)"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"256", "256"}, {"512", "512"}, {"1024", "1024"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_texture_max_vram_write_coalesce_height", "Max VRAM Write Coalesce Height", "Coalesce Height",
      "Maximum height of an incoming VRAM write that will be merged with the write above it.",
      nullptr, "texture_replacements",
      {{"0", "0 (Default)"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"256", "256"}, {"512", "512"}, {"1024", "1024"}, {nullptr, nullptr}},
      "0"
    },
    {
      "goosestation_texture_dump_width_threshold", "Dump Texture Width Threshold", "Dump Min Width",
      "Textures narrower than this are not dumped.",
      nullptr, "texture_replacements",
      {{"0", "0"}, {"8", "8"}, {"16", "16 (Default)"}, {"24", "24"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {nullptr, nullptr}},
      "16"
    },
    {
      "goosestation_texture_dump_height_threshold", "Dump Texture Height Threshold", "Dump Min Height",
      "Textures shorter than this are not dumped.",
      nullptr, "texture_replacements",
      {{"0", "0"}, {"8", "8"}, {"16", "16 (Default)"}, {"24", "24"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {nullptr, nullptr}},
      "16"
    },
    {
      "goosestation_vram_write_dump_width_threshold", "Dump VRAM Write Width Threshold", "VRAM Min Width",
      "VRAM writes narrower than this are not dumped.",
      nullptr, "texture_replacements",
      {{"0", "0"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128 (Default)"}, {"256", "256"}, {"512", "512"}, {nullptr, nullptr}},
      "128"
    },
    {
      "goosestation_vram_write_dump_height_threshold", "Dump VRAM Write Height Threshold", "VRAM Min Height",
      "VRAM writes shorter than this are not dumped.",
      nullptr, "texture_replacements",
      {{"0", "0"}, {"16", "16"}, {"32", "32"}, {"64", "64"}, {"128", "128 (Default)"}, {"256", "256"}, {"512", "512"}, {nullptr, nullptr}},
      "128"
    },

    {
      "goosestation_dma_max_slice_ticks", "DMA Max Slice Ticks", "DMA Slice",
      "Maximum number of ticks per DMA transfer slice. Lower values improve timing accuracy.",
      nullptr, "hacks",
      {{"1", "1"}, {"10", "10"}, {"50", "50"}, {"100", "100"}, {"200", "200"}, {"500", "500"}, {"1000", "1000 (Default)"}, {"2000", "2000"}, {"5000", "5000"}, {"10000", "10000"}, {nullptr, nullptr}},
      "1000"
    },
    {
      "goosestation_dma_halt_ticks", "DMA Halt Ticks", "DMA Halt",
      "Number of ticks the CPU halts during DMA. Affects DMA/CPU timing interaction.",
      nullptr, "hacks",
      {{"1", "1"}, {"10", "10"}, {"25", "25"}, {"50", "50"}, {"100", "100 (Default)"}, {"150", "150"}, {"200", "200"}, {"500", "500"}, {"1000", "1000"}, {"2000", "2000"}, {"5000", "5000"}, {"10000", "10000"}, {nullptr, nullptr}},
      "100"
    },
    {
      "goosestation_gpu_fifo_size", "GPU FIFO Size", "GPU FIFO",
      "Size of the GPU command FIFO buffer. Affects GPU/CPU timing.",
      nullptr, "hacks",
      {{"16", "16 (Default)"}, {"32", "32"}, {"64", "64"}, {"128", "128"}, {"256", "256"}, {"512", "512"}, {"1024", "1024"}, {"2048", "2048"}, {"4096", "4096"}, {nullptr, nullptr}},
      "16"
    },
    {
      "goosestation_gpu_max_run_ahead", "GPU Max Run-Ahead", "GPU Runahead",
      "Maximum number of ticks the GPU can run ahead of the CPU.",
      nullptr, "hacks",
      {{"0", "0"}, {"32", "32"}, {"64", "64"}, {"128", "128 (Default)"}, {"192", "192"}, {"256", "256"}, {"384", "384"}, {"512", "512"}, {"768", "768"}, {"1000", "1000"}, {nullptr, nullptr}},
      "128"
    },
    {
      "goosestation_mdec_use_old_routines", "Use Old MDEC Routines", "Old MDEC",
      "Use older MDEC decoding routines. May fix FMV issues in some games.",
      nullptr, "hacks",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },

    {
      "goosestation_gpu_disable_shader_cache", "Disable Shader Cache", "No Shader Cache",
      "Disable the GPU shader cache. Shaders will be recompiled each launch.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_dual_source_blend", "Disable Dual Source Blend", "No DSB",
      "Disable dual-source blending. May fix rendering on some GPU drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_framebuffer_fetch", "Disable Framebuffer Fetch", "No FB Fetch",
      "Disable framebuffer fetch extension. May fix rendering on some GPU drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_texture_buffers", "Disable Texture Buffers", "No Tex Buffers",
      "Disable texture buffer objects. May fix rendering on some GPU drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_texture_copy_to_self", "Disable Texture Copy to Self", "No Tex Self-Copy",
      "Disable texture self-copy optimization. May fix rendering artifacts.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_memory_import", "Disable Memory Import", "No Mem Import",
      "Disable memory import for VRAM uploads. May fix issues on some drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_raster_order_views", "Disable Raster Order Views", "No ROV",
      "Disable raster order views. May fix rendering on some GPU drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_compute_shaders", "Disable Compute Shaders", "No Compute",
      "Disable compute shader usage. May fix rendering on some GPU drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_compressed_textures", "Disable Compressed Textures", "No Compressed Tex",
      "Disable compressed texture formats. May fix rendering on some GPU drivers.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_show_vram", "Show VRAM", "Show VRAM",
      "Display the raw VRAM contents instead of the game output. Debug feature.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_textures", "Disable Textures", "No Textures",
      "Disables texturing in the emulated GPU, rendering every primitive with flat vertex colours. Debug feature.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_gpu_disable_vertex_lighting", "Disable Vertex Lighting", "No Vertex Lighting",
      "Disables vertex lighting in the emulated GPU, forcing all primitives to show raw texture colours. Debug feature.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_pcsx_expansion_region", "PCSX Expansion Region", "PCSX Expansion",
      "Enables the PCSX-Redux style expansion region, used by some homebrew for host communication.",
      nullptr, "advanced",
      {{"false", "Disabled"}, {"true", "Enabled"}, {nullptr, nullptr}},
      "false"
    },
    {
      "goosestation_log_level", "Log Level", "Log Level",
      "Verbosity of core messages sent to the frontend log.",
      nullptr, "advanced",
      {{"None", "None"}, {"Error", "Error"}, {"Warning", "Warning"}, {"Info", "Information"}, {"Verbose", "Verbose"}, {"Dev", "Developer (Default)"}, {"Debug", "Debug"}, {"Trace", "Trace"}, {nullptr, nullptr}},
      "Dev"
    },

    {nullptr, nullptr, nullptr, nullptr, nullptr, nullptr, {{nullptr, nullptr}}, nullptr},
  };

  s_static_option_cats = s_option_categories;
  s_static_option_defs = s_option_definitions;
  LibretroHost::PushCoreOptions(); // initial submission (no game loaded yet → base set only)

  static retro_core_options_update_display_callback update_display_cb = {};
  update_display_cb.callback = []() -> bool {
    const char* renderer = nullptr;
    GetVariable("goosestation_renderer", &renderer);
    const bool is_hw = renderer && (std::strcmp(renderer, "Software") != 0);

    const char* pgxp_val = nullptr;
    GetVariable("goosestation_pgxp_enable", &pgxp_val);
    const bool pgxp_on = pgxp_val && (std::strcmp(pgxp_val, "true") == 0);

    static const char* hw_only_keys[] = {
      "goosestation_resolution_scale",
      "goosestation_gpu_multisamples",
      "goosestation_texture_filter",
      "goosestation_sprite_texture_filter",
      "goosestation_dithering_mode",
      "goosestation_gpu_line_detect_mode",
      "goosestation_gpu_downsample_mode",
      "goosestation_gpu_downsample_scale",
      "goosestation_gpu_wireframe_mode",
      "goosestation_gpu_per_sample_shading",
      "goosestation_gpu_force_round_texcoords",
      "goosestation_gpu_texture_cache",
      "goosestation_gpu_software_readbacks",
      "goosestation_gpu_software_memory_states",
      "goosestation_gpu_scaled_interlacing",
    };
    retro_core_option_display opt = {};
    for (const char* key : hw_only_keys)
    {
      opt.key = key;
      opt.visible = is_hw;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* pgxp_sub_keys[] = {
      "goosestation_pgxp_culling",
      "goosestation_pgxp_texture_correction",
      "goosestation_pgxp_color_correction",
      "goosestation_pgxp_depth_buffer",
      "goosestation_pgxp_vertex_cache",
      "goosestation_pgxp_cpu",
      "goosestation_pgxp_preserve_proj_fp",
      "goosestation_pgxp_tolerance",
      "goosestation_pgxp_disable_2d",
      "goosestation_pgxp_transparent_depth",
      "goosestation_pgxp_depth_clear_threshold",
    };
    for (const char* key : pgxp_sub_keys)
    {
      opt.key = key;
      opt.visible = is_hw && pgxp_on;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    opt.key = "goosestation_pgxp_enable";
    opt.visible = is_hw;
    s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);

    {
      const char* ir_val = nullptr;
      GetVariable("goosestation_internal_runahead", &ir_val);
      opt.key = "goosestation_internal_runahead_analog";
      opt.visible = ir_val && (std::strcmp(ir_val, "Disabled") != 0);
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    const char* p1_val = nullptr;
    const char* p2_val = nullptr;
    GetVariable("goosestation_controller_1_type", &p1_val);
    GetVariable("goosestation_controller_2_type", &p2_val);
    std::string p1_type = p1_val ? p1_val : "AnalogController";
    std::string p2_type = p2_val ? p2_val : "None";

    auto port_has = [&](const char* t) {
      return p1_type == t || p2_type == t;
    };

    const bool has_dualshock = port_has("AnalogController");
    const bool has_analog_joystick = port_has("AnalogJoystick");
    const bool has_negcon = port_has("NeGcon");
    const bool has_negcon_rumble = port_has("NeGconRumble");
    const bool has_guncon = port_has("GunCon");
    const bool has_justifier = port_has("Justifier");
    const bool has_mouse = port_has("PlayStationMouse");
    const bool has_jogcon = port_has("JogCon");
    const bool has_ddgo = port_has("DDGoController");

    static const char* dualshock_keys[] = {
      "goosestation_analog_toggle_combo",
      "goosestation_analog_force_on_reset",
      "goosestation_analog_enabled",
      "goosestation_analog_dpad_in_digital",
      "goosestation_analog_shoulder_buttons",
      "goosestation_analog_trigger_buttons",
      "goosestation_dualshock_deadzone",
      "goosestation_dualshock_sensitivity",
      "goosestation_dualshock_button_deadzone",
      "goosestation_dualshock_invert_left",
      "goosestation_dualshock_invert_right",
      "goosestation_dualshock_vibration_large",
      "goosestation_dualshock_vibration_small",
    };
    for (const char* key : dualshock_keys)
    {
      opt.key = key;
      opt.visible = has_dualshock;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* analog_joystick_keys[] = {
      "goosestation_analogjoystick_deadzone",
      "goosestation_analogjoystick_sensitivity",
      "goosestation_analogjoystick_invert_left",
      "goosestation_analogjoystick_invert_right",
    };
    for (const char* key : analog_joystick_keys)
    {
      opt.key = key;
      opt.visible = has_analog_joystick;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* negcon_keys[] = {
      "goosestation_negcon_steering_deadzone",
      "goosestation_negcon_steering_saturation",
      "goosestation_negcon_steering_linearity",
      "goosestation_negcon_steering_scaling",
      "goosestation_negcon_i_deadzone",
      "goosestation_negcon_i_saturation",
      "goosestation_negcon_i_linearity",
      "goosestation_negcon_i_scaling",
      "goosestation_negcon_ii_deadzone",
      "goosestation_negcon_ii_saturation",
      "goosestation_negcon_ii_linearity",
      "goosestation_negcon_ii_scaling",
      "goosestation_negcon_l_deadzone",
      "goosestation_negcon_l_saturation",
      "goosestation_negcon_l_linearity",
      "goosestation_negcon_l_scaling",
    };
    for (const char* key : negcon_keys)
    {
      opt.key = key;
      opt.visible = has_negcon;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* negcon_rumble_keys[] = {
      "goosestation_negconrumble_steering_deadzone",
      "goosestation_negconrumble_steering_sensitivity",
      "goosestation_negconrumble_vibration_large",
      "goosestation_negconrumble_vibration_small",
    };
    for (const char* key : negcon_rumble_keys)
    {
      opt.key = key;
      opt.visible = has_negcon_rumble;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* guncon_keys[] = {
      "goosestation_guncon_x_scale",
      "goosestation_guncon_line_offset",
      "goosestation_guncon_tick_offset",
      "goosestation_guncon_left_click",
      "goosestation_guncon_right_click",
      "goosestation_guncon_middle_click",
      "goosestation_guncon_button4_click",
      "goosestation_guncon_button5_click",
      "goosestation_guncon_wheelup_click",
      "goosestation_guncon_wheeldown_click",
      "goosestation_guncon_hwheelup_click",
      "goosestation_guncon_hwheeldown_click",
    };
    for (const char* key : guncon_keys)
    {
      opt.key = key;
      opt.visible = has_guncon;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* justifier_keys[] = {
      "goosestation_justifier_x_scale",
      "goosestation_justifier_first_line",
      "goosestation_justifier_last_line",
      "goosestation_justifier_tick_offset",
      "goosestation_justifier_oob_frames",
      "goosestation_justifier_trigger_frames",
      "goosestation_justifier_release_frames",
      "goosestation_justifier_left_click",
      "goosestation_justifier_right_click",
      "goosestation_justifier_middle_click",
      "goosestation_justifier_button4_click",
      "goosestation_justifier_button5_click",
      "goosestation_justifier_wheelup_click",
      "goosestation_justifier_wheeldown_click",
      "goosestation_justifier_hwheelup_click",
      "goosestation_justifier_hwheeldown_click",
    };
    for (const char* key : justifier_keys)
    {
      opt.key = key;
      opt.visible = has_justifier;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* mouse_keys[] = {
      "goosestation_mouse_sensitivity_x",
      "goosestation_mouse_sensitivity_y",
    };
    for (const char* key : mouse_keys)
    {
      opt.key = key;
      opt.visible = has_mouse;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* jogcon_keys[] = {
      "goosestation_jogcon_deadzone",
      "goosestation_jogcon_sensitivity",
      "goosestation_jogcon_button_deadzone",
      "goosestation_jogcon_steering_deadzone",
    };
    for (const char* key : jogcon_keys)
    {
      opt.key = key;
      opt.visible = has_jogcon;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    static const char* ddgo_keys[] = {
      "goosestation_ddgo_deadzone",
      "goosestation_ddgo_sensitivity",
      "goosestation_ddgo_power_transition",
      "goosestation_ddgo_brake_transition",
    };
    for (const char* key : ddgo_keys)
    {
      opt.key = key;
      opt.visible = has_ddgo;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    const char* skip_engine_val = nullptr;
    GetVariable("goosestation_skip_engine", &skip_engine_val);
    const bool skip_on = skip_engine_val && (std::strcmp(skip_engine_val, "true") == 0);

    static const char* skip_sub_keys[] = {
      "goosestation_skip_trainer_controller",
      "goosestation_skip_cd_loads",
      "goosestation_skip_memory_card",
      "goosestation_skip_notifications",
    };
    for (const char* key : skip_sub_keys)
    {
      opt.key = key;
      opt.visible = skip_on;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    for (const std::string& rule_key : s_rule_option_keys)
    {
      opt.key = rule_key.c_str();
      opt.visible = skip_on;
      s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);
    }

    const char* cd_skip_val = nullptr;
    GetVariable("goosestation_skip_cd_loads", &cd_skip_val);
    opt.key = "goosestation_skip_cd_load_niceness";
    opt.visible = skip_on && cd_skip_val && (std::strcmp(cd_skip_val, "true") == 0);
    s_environment_callback(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_DISPLAY, &opt);

    return true;
  };
  cb(RETRO_ENVIRONMENT_SET_CORE_OPTIONS_UPDATE_DISPLAY_CALLBACK, &update_display_cb);
  LibretroHost::s_update_options_display = update_display_cb.callback;
  update_display_cb.callback();

  retro_disk_control_ext_callback disk_control = {};
  disk_control.set_eject_state = [](bool ejected) -> bool {
    LibretroHost::s_disk_control.ejected = ejected;
    if (ejected)
    {
      System::EjectDisc();
    }
    else if (LibretroHost::s_disk_control.image_index < LibretroHost::s_disk_control.image_count)
    {
      CDROM::SetLidState(false, false);
      if (LibretroHost::s_disk_control.has_sub_images)
      {
        System::SwitchMediaSubImage(LibretroHost::s_disk_control.image_index);
      }
      else
        System::InsertMedia(LibretroHost::s_disk_control.image_paths[LibretroHost::s_disk_control.image_index].c_str());
    }
    return true;
  };
  disk_control.get_eject_state = []() -> bool {
    return LibretroHost::s_disk_control.ejected;
  };
  disk_control.get_image_index = []() -> unsigned {
    return LibretroHost::s_disk_control.image_index;
  };
  disk_control.set_image_index = [](unsigned index) -> bool {
    if (index >= LibretroHost::s_disk_control.image_count)
      return false;
    LibretroHost::s_disk_control.image_index = index;
    return true;
  };
  disk_control.get_num_images = []() -> unsigned {
    return LibretroHost::s_disk_control.image_count;
  };
  disk_control.replace_image_index = [](unsigned index, const retro_game_info* info) -> bool {
    if (index >= LibretroHost::s_disk_control.image_count)
      return false;
    if (info && info->path)
    {
      LibretroHost::s_disk_control.image_paths[index] = info->path;
      LibretroHost::s_disk_control.image_labels[index] = Path::GetFileTitle(info->path);
    }
    return true;
  };
  disk_control.add_image_index = []() -> bool {
    LibretroHost::s_disk_control.image_count++;
    LibretroHost::s_disk_control.image_paths.emplace_back();
    LibretroHost::s_disk_control.image_labels.emplace_back();
    return true;
  };
  disk_control.set_initial_image = [](unsigned index, const char* path) -> bool {
    LibretroHost::s_disk_control.image_index = index;
    return true;
  };
  disk_control.get_image_path = [](unsigned index, char* path, size_t len) -> bool {
    if (index < LibretroHost::s_disk_control.image_count)
    {
      StringUtil::Strlcpy(path, LibretroHost::s_disk_control.image_paths[index], len);
      return true;
    }
    if (!LibretroHost::s_deferred_boot_path.empty())
    {
      StringUtil::Strlcpy(path, LibretroHost::s_deferred_boot_path, len);
      return true;
    }
    return false;
  };
  disk_control.get_image_label = [](unsigned index, char* label, size_t len) -> bool {
    if (index >= LibretroHost::s_disk_control.image_count)
      return false;
    StringUtil::Strlcpy(label, LibretroHost::s_disk_control.image_labels[index], len);
    return true;
  };
  cb(RETRO_ENVIRONMENT_SET_DISK_CONTROL_EXT_INTERFACE, &disk_control);
}

RETRO_API void retro_set_video_refresh(retro_video_refresh_t cb)
{
  s_video_refresh_callback = cb;
}

RETRO_API void retro_set_audio_sample(retro_audio_sample_t cb)
{
  s_audio_sample_callback = cb;
}

RETRO_API void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb)
{
  s_audio_sample_batch_callback = cb;
}

RETRO_API void retro_set_input_poll(retro_input_poll_t cb)
{
  s_input_poll_callback = cb;
}

RETRO_API void retro_set_input_state(retro_input_state_t cb)
{
  s_input_state_callback = cb;
}

RETRO_API void retro_init(void)
{
  const char* system_dir = nullptr;
  const char* save_dir = nullptr;
  const char* content_dir = nullptr;

  if (s_environment_callback(RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY, &system_dir) && system_dir)
    LibretroHost::s_system_directory = system_dir;
  if (s_environment_callback(RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY, &save_dir) && save_dir)
    LibretroHost::s_save_directory = save_dir;
  SkipTrainer::SetStateDirectory(LibretroHost::s_save_directory);
  if (!LibretroHost::s_system_directory.empty())
  {
    const std::string goose_dir = LibretroHost::s_system_directory + "/goosestation";
    FileSystem::EnsureDirectoryExists(goose_dir.c_str(), false);
    SkipEngine::SetRulesPath(goose_dir + "/skip_rules.yaml");
  }
  if (s_environment_callback(RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY, &content_dir) && content_dir)
    LibretroHost::s_core_assets_directory = content_dir;

  Log::RegisterCallback(DuckStationLogCallback, nullptr);

  Error error;
  if (!Core::PerformEarlyHardwareChecks(&error)) {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] EarlyHWChecks failed: %s\n", error.GetDescription().c_str());
    return;
  }

  const char* fastmem_value = nullptr;
  const bool fastmem_is_mmap = !GetVariable("goosestation_cpu_fastmem_mode", &fastmem_value) ||
                               std::strcmp(fastmem_value, "MMap") == 0;
  MemMap::SetSharedMemoryCodeMapping(fastmem_is_mmap);

  if (!Core::ProcessStartup(&error))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] ProcessStartup() failed: %s\n", error.GetDescription().c_str());
    return;
  }
  LibretroHost::s_system_initialized = true;

  if (!LibretroHost::InitializeFoldersAndConfig(&error))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] InitializeFoldersAndConfig() failed: %s\n",
                error.GetDescription().c_str());
    return;
  }

  if (!Core::CoreThreadInitialize(false, &error))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] CoreThreadInitialize() failed: %s\n",
                error.GetDescription().c_str());
    return;
  }

  LibretroHost::s_core_initialized = true;

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Initialized successfully\n");
}

RETRO_API void retro_deinit(void)
{
  if (LibretroHost::s_game_loaded)
  {
    System::ShutdownSystem(false);
    LibretroHost::s_game_loaded = false;
  }

  if (LibretroHost::s_core_initialized)
  {
    LibretroHost::ProcessCoreThreadEvents();
    Core::CoreThreadShutdown();
    LibretroHost::s_core_initialized = false;
  }

  if (LibretroHost::s_system_initialized)
  {
    Core::ProcessShutdown();
    LibretroHost::s_system_initialized = false;
  }

  Log::UnregisterCallback(DuckStationLogCallback, nullptr);

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deinitialized\n");
}

RETRO_API unsigned retro_api_version(void)
{
  return RETRO_API_VERSION;
}

RETRO_API void retro_get_system_info(struct retro_system_info* info)
{
  std::memset(info, 0, sizeof(*info));
  info->library_name = "GooseStation";
  info->library_version = GOOSESTATION_VERSION "+" GOOSE_UPSTREAM_ID " (" __DATE__ " " __TIME__ ")";
  info->valid_extensions = "cue|bin|img|mdf|chd|pbp|iso|m3u|exe|psf|psxexe";
  info->need_fullpath = true;
  info->block_extract = true;
}

RETRO_API void retro_get_system_av_info(struct retro_system_av_info* info)
{
  std::memset(info, 0, sizeof(*info));

  if (System::IsValid() && !GPU::IsDisplayDisabled())
  {
    const GSVector2i video_size = GPU::GetCRTCVideoSize();
    info->geometry.base_width = static_cast<unsigned>(video_size.x);
    info->geometry.base_height = static_cast<unsigned>(video_size.y);
    if (info->geometry.base_width == 0 || info->geometry.base_height == 0)
    {
      info->geometry.base_width = 320;
      info->geometry.base_height = 240;
    }
  }
  else
  {
    constexpr u32 PAL_ACTIVE_LINES = 288;
    constexpr u32 NTSC_ACTIVE_LINES = 240;
    info->geometry.base_width = 320;
    info->geometry.base_height =
      (LibretroHost::s_console_region == ConsoleRegion::PAL) ? PAL_ACTIVE_LINES : NTSC_ACTIVE_LINES;
  }

  const char* renderer_value = nullptr;
  const bool configured_hw_renderer =
    !System::IsValid() && GetVariable("goosestation_renderer", &renderer_value) &&
    std::strcmp(renderer_value, "Software") != 0;
  if (LibretroHost::s_hw_render_enabled || configured_hw_renderer)
  {
#ifdef __SWITCH__
    const bool configured_deko3d =
      renderer_value && std::strcmp(renderer_value, "Deko3D") == 0;
    const bool deko3d = LibretroHost::s_deko3d_hw_path_enabled || configured_deko3d;
#else
    static constexpr bool deko3d = false;
#endif
    const unsigned presentation_scale_limit = GetHWPresentationScaleLimit(deko3d);

    unsigned scale = g_settings.gpu_resolution_scale;
    GPUDownsampleMode downsample_mode = g_settings.gpu_downsample_mode;
    unsigned downsample_scale = g_settings.gpu_downsample_scale;
    if (!System::IsValid())
    {
      const char* value = nullptr;
      if (GetVariable("goosestation_resolution_scale", &value))
        scale = static_cast<unsigned>(std::strtoul(value, nullptr, 10));
      if (GetVariable("goosestation_gpu_downsample_mode", &value))
        downsample_mode = Settings::ParseDownsampleModeName(value).value_or(GPUDownsampleMode::Disabled);
      if (GetVariable("goosestation_gpu_downsample_scale", &value))
        downsample_scale = static_cast<unsigned>(std::strtoul(value, nullptr, 10));
    }

    scale = std::max(scale, 1u);
    if (downsample_mode == GPUDownsampleMode::Box)
    {
      unsigned ds = std::min(scale, downsample_scale);
      while (ds > 1 && (scale % ds) != 0)
        ds--;
      scale = ds;
    }
    scale = std::min(scale, presentation_scale_limit);
    info->geometry.max_width = VRAM_WIDTH * scale;
    info->geometry.max_height = VRAM_HEIGHT * scale;
  }
  else
  {
    info->geometry.max_width = VRAM_WIDTH;
    info->geometry.max_height = VRAM_HEIGHT;
  }
  info->geometry.aspect_ratio =
    GetDisplayAspectRatioFloat(info->geometry.base_width, info->geometry.base_height);
  info->timing.fps = static_cast<double>(System::IsValid() ? System::GetVideoFrameRate()
                                                            : LibretroHost::GetHardwareFrameRate());
  info->timing.sample_rate = 44100.0;
}

RETRO_API void retro_set_controller_port_device([[maybe_unused]] unsigned port, [[maybe_unused]] unsigned device)
{
}

RETRO_API void retro_reset(void)
{
  if (System::IsValid())
    System::ResetSystem();
  LibretroHost::s_analog_enabled_last = -1; // analog mode resets with the console; re-sync the option
}

RETRO_API void retro_run(void)
{
  if (LibretroHost::s_deferred_boot_pending || LibretroHost::s_context_lost)
    return;

  if (!LibretroHost::s_game_loaded || !System::IsValid())
    return;

  if (LibretroHost::s_hw_render_enabled && g_gpu_device
      && g_gpu_device->GetRenderAPI() != RenderAPI::Deko3D
#ifdef ENABLE_VULKAN
      && !LibretroHost::s_using_vulkan_renderer
#endif
  )
  {
    static_cast<OpenGLDevice*>(g_gpu_device.get())->InvalidateCachedState();

    glUseProgram(0);
    glBindVertexArray(0);
    for (GLuint i = 0; i < 8; i++)
    {
      glActiveTexture(GL_TEXTURE0 + i);
      glBindTexture(GL_TEXTURE_2D, 0);
      glBindSampler(i, 0);
    }
    glActiveTexture(GL_TEXTURE0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
  }

  LibretroHost::UpdateVariables();
  if (LibretroHost::s_sync_options_display_pending)
  {
    LibretroHost::s_sync_options_display_pending = false;
    if (LibretroHost::s_update_options_display)
      LibretroHost::s_update_options_display();
  }

  if (LibretroHost::s_ra_runahead_conflict)
  {
    LibretroHost::s_ra_runahead_conflict = false;
    LibretroHost::s_internal_runahead_frames = 0;
    LibretroHost::s_ir_ring_count = 0;
    LibretroHost::s_ir_ring_head = 0;
    LibretroHost::s_ir_have_digest = false;
    retro_variable var = {"goosestation_internal_runahead", "Disabled"};
    s_environment_callback(RETRO_ENVIRONMENT_SET_VARIABLE, &var);
    Trainer::ShowMessage("Can't enable Internal Run-Ahead: disable RetroArch Run-Ahead/Rewind first");
  }
  LibretroHost::UpdateControllers();
  Trainer::PollController(); // controller-chord trainer hotkeys (reads the just-polled input)
  LibretroHost::SyncAnalogModeOption();

  LibretroHost::s_frame_done = false;
  LibretroHost::s_shutdown_requested = false;

  if (System::IsPaused())
    System::PauseSystem(false);

  LibretroHost::ExecuteWithInternalRunahead();
  SkipTrainer::Update();
  LibretroHost::DrawInternalFPS();
  Trainer::DrawReport();

  if (SkipEngine::Update() == SkipEngine::Event::Started)
  {
    SPU::SetAudioOutputMuted(true);
    u32 skip_guard = 0;
    while (SkipEngine::IsSkipping() && skip_guard < 100000)
    {
      // Per-frame setup, mirroring retro_run: each completed frame leaves the system
      LibretroHost::s_frame_done = false;
      LibretroHost::s_shutdown_requested = false;
      if (System::IsPaused())
        System::PauseSystem(false);
      System::Execute();
      SkipEngine::Update();
      skip_guard++;
    }
    SPU::SetAudioOutputMuted(false);

    LibretroHost::s_ir_ring_count = 0;
    LibretroHost::s_ir_have_digest = false;

    if (SkipEngine::ShouldAnnounceLastSkip())
    {
      char buf[96];
      const std::string& rule_name = SkipEngine::ActiveRuleName();
      if (rule_name.empty())
        std::snprintf(buf, sizeof(buf), "Skipped %u frames", SkipEngine::LastSkipFrames());
      else
        std::snprintf(buf, sizeof(buf), "%s: skipped %u frames", rule_name.c_str(), SkipEngine::LastSkipFrames());
      Trainer::ShowMessage(buf);
    }
  }

  const bool display_disabled_after = GPU::IsDisplayDisabled();

  {
    u32 content_w, content_h;
    if (!display_disabled_after)
    {
      const GSVector2i video_size = GPU::GetCRTCVideoSize();
      content_w = static_cast<u32>(video_size.x);
      content_h = static_cast<u32>(video_size.y);
      if (content_w == 0 || content_h == 0)
      {
        content_w = 320;
        content_h = 240;
      }
    }
    else
    {
      content_w = 320;
      content_h = 240;
    }
    const auto [crop_top, crop_bottom] = GetFMVCrop(content_w, content_h);
    const u32 cropped_h = content_h - crop_top - crop_bottom;
    const float ar = GetDisplayAspectRatioFloat(content_w, cropped_h);

    const bool geometry_changed = content_w != LibretroHost::s_last_geometry_width ||
                                  cropped_h != LibretroHost::s_last_geometry_height ||
                                  ar != LibretroHost::s_last_aspect_ratio;
    if (geometry_changed)
    {
      LibretroHost::s_last_geometry_width = content_w;
      LibretroHost::s_last_geometry_height = cropped_h;
      LibretroHost::s_last_aspect_ratio = ar;

      struct retro_system_av_info avi;
      retro_get_system_av_info(&avi);
      struct retro_game_geometry geom = {};
      geom.base_width = content_w;
      geom.base_height = cropped_h;
      geom.max_width = avi.geometry.max_width;
      geom.max_height = avi.geometry.max_height;
      geom.aspect_ratio = ar;
      s_environment_callback(RETRO_ENVIRONMENT_SET_GEOMETRY, &geom);
    }
  }

  const int av_mask = LibretroHost::QueryAudioVideoEnable();
  const bool video_enabled = (av_mask & RETRO_AV_ENABLE_VIDEO) != 0;
  const bool audio_enabled = (av_mask & RETRO_AV_ENABLE_AUDIO) != 0;

  if (!video_enabled)
  {
    if (s_video_refresh_callback)
      s_video_refresh_callback(NULL, LibretroHost::s_last_geometry_width ? LibretroHost::s_last_geometry_width : 320,
                               LibretroHost::s_last_geometry_height ? LibretroHost::s_last_geometry_height : 240, 0);
  }
#ifdef __SWITCH__
  else if (g_gpu_device && g_gpu_device->GetRenderAPI() == RenderAPI::Deko3D)
  {
    if (LibretroHost::s_deko3d_hw_path_enabled)
      LibretroHost::PushDeko3DHWVideoFrame();
    else
      LibretroHost::PushDeko3DVideoFrame();
  }
#endif
  else if (LibretroHost::s_hw_render_enabled)
  {
#ifdef ENABLE_VULKAN
    if (LibretroHost::s_using_vulkan_renderer)
      LibretroHost::PushVulkanHWVideoFrame();
    else
#endif
      LibretroHost::PushHWVideoFrame();
  }
  else
    LibretroHost::PushVideoFrame();

  LibretroHost::PushAudioSamples(audio_enabled);
}

static bool LoadGame(const struct retro_game_info* game, const char* exe_override)
{
  if (!LibretroHost::s_core_initialized)
    return false;

  LibretroHost::s_boot_exe_override = exe_override ? exe_override : "";

  bool supports_achievements = true;
  s_environment_callback(RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS, &supports_achievements);

  const char* game_path = (game && game->path) ? game->path : nullptr;

  if (game_path)
  {
    const char* region_value = nullptr;
    GetVariable("goosestation_region", &region_value);
    const bool auto_region = !region_value || std::strcmp(region_value, "Auto") == 0;
    if (!auto_region)
    {
      LibretroHost::s_console_region = Settings::ParseConsoleRegionName(region_value).value_or(ConsoleRegion::NTSC_U);
    }
    else
    {
      Error error;
      auto cdi = CDImage::Open(game_path, false, &error);
      if (cdi)
        LibretroHost::s_console_region = System::GetConsoleRegionForDiscRegion(System::GetRegionForImage(cdi.get()));
      else
        LibretroHost::s_console_region = ConsoleRegion::NTSC_U;
    }
  }

  enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_XRGB8888;
  if (!s_environment_callback(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &fmt))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] XRGB8888 pixel format not supported\n");
    return false;
  }

  if (!s_environment_callback(RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE, &s_rumble_interface))
    s_rumble_interface = {};

  Controller::s_vibration_callback = [](u32 pad_index, u32 motor, float intensity) {
    if (!s_rumble_interface.set_rumble_state)
      return;
    const u16 strength = static_cast<u16>(intensity * 65535.0f);
    s_rumble_interface.set_rumble_state(pad_index,
                                       (motor == 1) ? RETRO_RUMBLE_STRONG : RETRO_RUMBLE_WEAK,
                                       strength);
  };

  {
    const char* renderer_value = nullptr;
    GetVariable("goosestation_renderer", &renderer_value);
    if (renderer_value && (std::strcmp(renderer_value, "OpenGL") == 0))
    {
      const auto lock = Core::GetSettingsLock();
      SettingsInterface& si = *Core::GetBaseSettingsLayer();
      si.SetStringValue("GPU", "Renderer", renderer_value);

      if (LibretroHost::SetupHWRender())
      {
        LibretroHost::s_deferred_boot_pending = true;
        LibretroHost::s_deferred_boot_path = game_path ? game_path : "";
        LibretroLog(RETRO_LOG_INFO, "[GooseStation] HW render: deferring boot until context_reset\n");
        return true;
      }
      else
      {
        si.SetStringValue("GPU", "Renderer", Settings::GetRendererName(GPURenderer::Software));
      }
    }
#ifdef ENABLE_VULKAN
    else if (renderer_value && (std::strcmp(renderer_value, "Vulkan") == 0))
    {
      const auto lock = Core::GetSettingsLock();
      SettingsInterface& si = *Core::GetBaseSettingsLayer();
      si.SetStringValue("GPU", "Renderer", renderer_value);

      if (LibretroHost::SetupVulkanHWRender())
      {
        LibretroHost::s_deferred_boot_pending = true;
        LibretroHost::s_deferred_boot_path = game_path ? game_path : "";
        LibretroLog(RETRO_LOG_INFO, "[GooseStation] Vulkan HW render: deferring boot until context_reset\n");
        return true;
      }
      else
      {
        si.SetStringValue("GPU", "Renderer", Settings::GetRendererName(GPURenderer::Software));
      }
    }
#endif
#ifdef __SWITCH__
    else if (renderer_value && (std::strcmp(renderer_value, "Deko3D") == 0))
    {
      const auto lock = Core::GetSettingsLock();
      SettingsInterface& si = *Core::GetBaseSettingsLayer();
      si.SetStringValue("GPU", "Renderer", renderer_value);
      if (LibretroHost::SetupDeko3DHWRender())
      {
        LibretroHost::s_deferred_boot_pending = true;
        LibretroHost::s_deferred_boot_path    = game_path ? game_path : "";
        LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deko3D HW render: deferring boot until context_reset\n");
        return true;
      }
      LibretroLog(RETRO_LOG_INFO, "[GooseStation] Deko3D renderer selected (CPU readback fallback)\n");
    }
#endif
  }

  LibretroHost::UpdateVariables(true);

  SystemBootParameters params;
  if (game_path)
    params.path = game_path;
  params.override_exe = LibretroHost::s_boot_exe_override;
  params.media_playlist_index = LibretroHost::s_disk_control.image_index;

  Error error;
  if (System::BootSystem(std::move(params), &error) != System::BootResult::Success)
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] BootSystem() failed: %s\n", error.GetDescription().c_str());
    return false;
  }

  if (game_path)
  {
    if (System::HasMediaSubImages())
    {
      LibretroHost::s_disk_control.has_sub_images = true;
      LibretroHost::s_disk_control.image_index = System::GetMediaSubImageIndex();
      LibretroHost::s_disk_control.image_count = System::GetMediaSubImageCount();
      LibretroHost::s_disk_control.image_paths.clear();
      LibretroHost::s_disk_control.image_labels.clear();
      for (u32 i = 0; i < LibretroHost::s_disk_control.image_count; i++)
      {
        const std::string sub_path = System::GetMediaSubImagePath(i);
        LibretroHost::s_disk_control.image_paths.push_back(sub_path.empty() ? game_path : sub_path);
        LibretroHost::s_disk_control.image_labels.push_back(System::GetMediaSubImageTitle(i));
      }
    }
    else
    {
      LibretroHost::s_disk_control.image_index = 0;
      LibretroHost::s_disk_control.image_count = 1;
      LibretroHost::s_disk_control.image_paths.clear();
      LibretroHost::s_disk_control.image_paths.push_back(game_path);
      LibretroHost::s_disk_control.image_labels.clear();
      LibretroHost::s_disk_control.image_labels.push_back(std::string(Path::GetFileTitle(game_path)));
    }
  }
  else
  {
    LibretroHost::s_disk_control.image_index = 0;
    LibretroHost::s_disk_control.image_count = 0;
    LibretroHost::s_disk_control.image_paths.clear();
    LibretroHost::s_disk_control.image_labels.clear();
  }

  LibretroHost::s_game_loaded = true;
  LibretroHost::s_analog_enabled_last = -1; // re-sync the Analog Enabled option to this game's boot state
  LibretroHost::s_sync_options_display_pending = true;

  LibretroHost::s_save_state_buffer.resize(System::GetMaxSaveStateSize(g_settings.cpu_enable_8mb_ram, g_settings.gpu_texture_cache));

  LibretroHost::SetInputDescriptors();

  {
    struct retro_system_av_info avi;
    retro_get_system_av_info(&avi);
    LibretroHost::s_last_geometry_width = avi.geometry.base_width;
    LibretroHost::s_last_geometry_height = avi.geometry.base_height;
    LibretroHost::s_last_aspect_ratio = avi.geometry.aspect_ratio;
    LibretroHost::s_last_fps = avi.timing.fps;
    LibretroHost::s_av_info_live = true;
  }

  LibretroLog(RETRO_LOG_INFO, "[GooseStation] %s\n", game_path ? game_path : "BIOS shell (no content)");
  return true;
}

RETRO_API bool retro_load_game(const struct retro_game_info* game)
{
  return LoadGame(game, nullptr);
}

RETRO_API bool retro_load_game_special(unsigned game_type, const struct retro_game_info* info, size_t num_info)
{
  if (game_type != LibretroHost::EXE_DISC_SUBSYSTEM_ID || !info || num_info != 2 ||
      !info[0].path || !info[0].path[0] || !info[1].path || !info[1].path[0])
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] exedisc requires a disc image and a boot executable, in that order\n");
    return false;
  }
  if (!System::IsDiscPath(info[0].path) || !System::IsExePath(info[1].path))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] exedisc received an unsupported disc or executable extension\n");
    return false;
  }

  return LoadGame(&info[0], info[1].path);
}

RETRO_API void retro_unload_game(void)
{
  SkipTrainer::Save();

  if (LibretroHost::s_game_loaded && System::IsValid())
  {
    System::ShutdownSystem(false);
    LibretroHost::s_game_loaded = false;
  }

  LibretroHost::s_deferred_boot_pending = false;
  LibretroHost::s_deferred_boot_path.clear();
  LibretroHost::s_boot_exe_override.clear();
  LibretroHost::s_context_lost = false;
  LibretroHost::s_hw_render_enabled = false;
  LibretroHost::s_hw_context_valid = false;
  LibretroHost::s_hw_render_callback = {};
  LibretroHost::s_boot_renderer.clear();
#ifdef ENABLE_VULKAN
  LibretroHost::s_using_vulkan_renderer = false;
  LibretroHost::s_vulkan_render_interface = nullptr;
#endif
  LibretroHost::s_disk_control = {};
  LibretroHost::s_save_state_buffer.clear();
#ifdef __SWITCH__
  LibretroHost::s_deko3d_hw_path_enabled = false;
  LibretroHost::s_deko3d_iface = nullptr;
  Deko3DDevice::SetExternalDevice(nullptr);
#endif
}

RETRO_API unsigned retro_get_region(void)
{
  return System::IsPALRegion() ? RETRO_REGION_PAL : RETRO_REGION_NTSC;
}


namespace {
constexpr u32 RUNAHEAD_BRIDGE_SLOTS = 1;
constexpr u32 RUNAHEAD_BRIDGE_MAGIC = 0x52487347u; // "GsHR"
struct RunaheadBridgeToken
{
  u32 magic;
  u32 slot;
  u32 generation;
};
u32 s_runahead_bridge_counter = 0;
u32 s_runahead_bridge_slot_gen[RUNAHEAD_BRIDGE_SLOTS] = {};

retro_savestate_context QuerySavestateContext()
{
  int ctx = RETRO_SAVESTATE_CONTEXT_NORMAL;
  if (s_environment_callback)
    s_environment_callback(RETRO_ENVIRONMENT_GET_SAVESTATE_CONTEXT, &ctx);
  return static_cast<retro_savestate_context>(ctx);
}
} // namespace

RETRO_API size_t retro_serialize_size(void)
{
  return System::GetMaxSaveStateSize(g_settings.cpu_enable_8mb_ram, g_settings.gpu_texture_cache);
}

RETRO_API bool retro_serialize(void* data, size_t size)
{
  if (!System::IsValid())
    return false;

  const retro_savestate_context ctx = QuerySavestateContext();

  if (LibretroHost::s_internal_runahead_frames > 0 && ctx == RETRO_SAVESTATE_CONTEXT_RUNAHEAD_SAME_INSTANCE)
    LibretroHost::s_ra_runahead_conflict = true;

  if (LibretroHost::s_internal_runahead_frames == 0 && ctx == RETRO_SAVESTATE_CONTEXT_RUNAHEAD_SAME_INSTANCE &&
      size >= sizeof(RunaheadBridgeToken))
  {
    CPU::PGXP::SetForceSavePGXPState(true);

    if (System::AllocateRunaheadBridgeSlots(RUNAHEAD_BRIDGE_SLOTS))
    {
      const u32 generation = ++s_runahead_bridge_counter;
      const u32 slot = generation % RUNAHEAD_BRIDGE_SLOTS;
      if (System::SaveRunaheadBridgeSlot(slot))
      {
        s_runahead_bridge_slot_gen[slot] = generation;
        const RunaheadBridgeToken token{RUNAHEAD_BRIDGE_MAGIC, slot, generation};
        std::memcpy(data, &token, sizeof(token));
        return true;
      }
    }
    // Bridge unavailable — fall through to the full state.
  }

  size_t state_size = 0;
  Error error;
  if (!System::SaveStateDataToBuffer(std::span<u8>(static_cast<u8*>(data), size), &state_size, &error))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] SaveState failed: %s\n", error.GetDescription().c_str());
    return false;
  }

  return true;
}

RETRO_API bool retro_unserialize(const void* data, size_t size)
{
  if (!System::IsValid())
    return false;

  if (size >= sizeof(RunaheadBridgeToken))
  {
    RunaheadBridgeToken token;
    std::memcpy(&token, data, sizeof(token));
    if (token.magic == RUNAHEAD_BRIDGE_MAGIC)
    {
      if (token.slot < RUNAHEAD_BRIDGE_SLOTS && s_runahead_bridge_slot_gen[token.slot] == token.generation &&
          System::LoadRunaheadBridgeSlot(token.slot))
      {
        return true;
      }

      LibretroLog(RETRO_LOG_WARN, "[GooseStation] Stale runahead bridge token (slot %u gen %u)\n", token.slot,
                  token.generation);
      return false;
    }
  }

  Error error;
  if (!System::LoadStateDataFromBuffer(std::span<const u8>(static_cast<const u8*>(data), size),
                                       SAVE_STATE_VERSION, &error, true))
  {
    LibretroLog(RETRO_LOG_ERROR, "[GooseStation] LoadState failed: %s\n", error.GetDescription().c_str());
    return false;
  }

  return true;
}


RETRO_API void* retro_get_memory_data(unsigned id)
{
  switch (id)
  {
    case RETRO_MEMORY_SYSTEM_RAM:
      return g_bus.unprotected_ram;
    default:
      return nullptr;
  }
}

RETRO_API size_t retro_get_memory_size(unsigned id)
{
  switch (id)
  {
    case RETRO_MEMORY_SYSTEM_RAM:
      return g_bus.ram_size;
    default:
      return 0;
  }
}


RETRO_API void retro_cheat_reset(void)
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] retro_cheat_reset called\n");
  Cheats::ClearLibretroCheats();
}

RETRO_API void retro_cheat_set(unsigned index, bool enabled, const char* code)
{
  LibretroLog(RETRO_LOG_INFO, "[GooseStation] retro_cheat_set(%u, %s, \"%s\")\n",
              index, enabled ? "true" : "false", code ? code : "(null)");
  Cheats::SetLibretroCheat(index, enabled, code);
}
PATCHEND
mkdir -p 'src/goosestation-libretro/overlays'
# Add: src/goosestation-libretro/overlays/cursor_only.cfg
cat > 'src/goosestation-libretro/overlays/cursor_only.cfg' <<'PATCHEND'
overlays = 1
overlay0_full_screen = true
overlay0_descs = 0
PATCHEND
mkdir -p 'src/goosestation-libretro'
# Add: src/goosestation-libretro/version.h
cat > 'src/goosestation-libretro/version.h' <<'PATCHEND'
#pragma once

#define GOOSESTATION_VERSION "0.6.12"

#ifndef GOOSE_UPSTREAM_ID
#define GOOSE_UPSTREAM_ID "dev"
#endif
PATCHEND
# Modify: src/util/CMakeLists.txt
ed -s 'src/util/CMakeLists.txt' <<'PATCHEND'
277a

include("${CMAKE_SOURCE_DIR}/CMakeModules/GooseUtilOverrides.cmake")
.
wq
PATCHEND
# Modify: src/util/audio_stream.cpp
ed -s 'src/util/audio_stream.cpp' <<'PATCHEND'
122d
121a
#endif
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
114a
#ifndef __LIBRETRO__
.
95d
94a
#endif
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
91a
#ifndef __LIBRETRO__
.
77a
#endif
.
74a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/util/cd_image.cpp
ed -s 'src/util/cd_image.cpp' <<'PATCHEND'
440a
std::string CDImage::GetSubImagePath(u32 index) const
{
  return {};
}

.
wq
PATCHEND
# Modify: src/util/cd_image.h
ed -s 'src/util/cd_image.h' <<'PATCHEND'
287a
  virtual std::string GetSubImagePath(u32 index) const;

.
wq
PATCHEND
# Modify: src/util/cd_image_device.cpp
ed -s 'src/util/cd_image_device.cpp' <<'PATCHEND'
1621a
#else

std::unique_ptr<CDImage> CDImage::OpenDeviceImage(const char* path, Error* error)
{
  return {};
}

std::vector<std::pair<std::string, std::string>> CDImage::GetDeviceList()
{
  return {};
}

bool CDImage::IsDeviceName(const char* path)
{
  return false;
}

.
689d
688a
#elif defined(__linux__) && !defined(__ANDROID__)
.
185d
184a
#if defined(_WIN32) && defined(_MSC_VER)
.
wq
PATCHEND
# Modify: src/util/cd_image_m3u.cpp
ed -s 'src/util/cd_image_m3u.cpp' <<'PATCHEND'
158a
std::string CDImageM3u::GetSubImagePath(u32 index) const
{
  if (index < m_entries.size())
    return m_entries[index].filename;

  return {};
}

.
36a
  std::string GetSubImagePath(u32 index) const override;
.
wq
PATCHEND
# Modify: src/util/core_audio_stream.cpp
ed -s 'src/util/core_audio_stream.cpp' <<'PATCHEND'
931a
#endif // !__LIBRETRO__
.
614a
#ifdef __LIBRETRO__
void CoreAudioStream::StretchAllocate() {}
void CoreAudioStream::StretchDestroy() {}
void CoreAudioStream::StretchWriteBlock(const float*) {}
void CoreAudioStream::StretchUpdateParameters(const AudioStreamParameters&) {}
void CoreAudioStream::StretchUnderrun() {}
void CoreAudioStream::StretchOverrun() {}
void CoreAudioStream::EmptyStretchBuffers() {}
void CoreAudioStream::UpdateStretchTempo() {}
float CoreAudioStream::AddAndGetAverageTempo(float) { return 1.0f; }
#else
.
487a
#endif
.
483a
#ifndef __LIBRETRO__
.
476a
#endif
.
470a
#ifndef __LIBRETRO__
.
258a
}

u32 CoreAudioStream::DrainSamples(SampleType* output, u32 max_frames)
{
  const u32 available = GetBufferedFramesRelaxed();
  const u32 frames_to_read = std::min(available, max_frames);
  if (frames_to_read == 0)
    return 0;

  u32 rpos = m_rpos.load(std::memory_order_acquire);

  u32 end = m_buffer_size - rpos;
  if (end > frames_to_read)
    end = frames_to_read;

  if (end > 0)
  {
    std::memcpy(output, &m_buffer[rpos * NUM_CHANNELS], end * NUM_CHANNELS * sizeof(SampleType));
    rpos += end;
    rpos = (rpos == m_buffer_size) ? 0 : rpos;
  }

  const u32 start = frames_to_read - end;
  if (start > 0)
  {
    std::memcpy(&output[end * NUM_CHANNELS], &m_buffer[0], start * NUM_CHANNELS * sizeof(SampleType));
    rpos = start;
  }

  m_rpos.store(rpos, std::memory_order_release);
  return frames_to_read;
.
131a
#endif
.
129a
#ifdef __LIBRETRO__
    m_paused = false;
#else
.
16a
#endif
.
14a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/util/core_audio_stream.h
ed -s 'src/util/core_audio_stream.h' <<'PATCHEND'
111a
  u32 DrainSamples(SampleType* output, u32 max_frames);

.
wq
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_device.cpp
cat > 'src/util/deko3d_device.cpp' <<'PATCHEND'
// SPDX-FileCopyrightText: 2019-2024 Connor McLaughlin <stenzek@gmail.com>
// SPDX-License-Identifier: CC-BY-NC-ND-4.0

#include "deko3d_device.h"
#include "deko3d_pipeline.h"
#include "deko3d_stream_buffer.h"
#include "deko3d_texture.h"

#include "common/align.h"
#include "common/assert.h"
#include "common/bitutils.h"
#include "common/error.h"
#include "common/log.h"
#include "common/string_util.h"
#include "common/timer.h"

#include <array>
#include <atomic>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <utility>

#include <switch.h>
#include <uam.h>

LOG_CHANNEL(GPUDevice);

namespace {
enum : u32
{
  GENERAL_HEAP_SIZE = 1024 * 1024 * 256,
  TEXTURE_HEAP_SIZE = 1024 * 1024 * 512,
  SHADER_HEAP_SIZE = 1024 * 1024 * 32,

  MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME = 1024,

  GENERAL_HEAP_MAX_ALLOCS = 4096,
  TEXTURE_HEAP_MAX_ALLOCS = 4096,
  SHADER_HEAP_MAX_ALLOCS = 4096,

  VERTEX_BUFFER_SIZE = 32 * 1024 * 1024,
  INDEX_BUFFER_SIZE = 16 * 1024 * 1024,
  UNIFORM_BUFFER_SIZE = 8 * 1024 * 1024,
  TEXTURE_BUFFER_SIZE = 64 * 1024 * 1024,

  MAX_UNIFORM_BUFFER_SIZE = DK_UNIFORM_BUF_MAX_SIZE,
  COMMAND_BUFFER_GROW_MIN = 1024 * 1024,
};

void Deko3D_DebugOut(void* userData, const char* context, DkResult result, const char* message)
{
  if (result == DkResult_Success)
    DEBUG_LOG("deko3d: {}", message);
  else
    ERROR_LOG("deko3d error ({}): {}", static_cast<int>(result), message);
}

void Deko3D_CmdBufAddMem(void* userData, DkCmdBuf cmdbuf, size_t min_req_size)
{
  auto* device = reinterpret_cast<Deko3DDevice*>(userData);
  device->AddCommandBufferMemory(cmdbuf, min_req_size);
}
} // namespace

Deko3DDevice::Deko3DDevice() = default;
Deko3DDevice::~Deko3DDevice() = default;

namespace {
DkDevice s_external_dk_device = nullptr;
} // namespace

void Deko3DDevice::SetExternalDevice(DkDevice device)
{
  s_external_dk_device = device;
}

Deko3DStreamBuffer* Deko3DDevice::GetTextureUploadBuffer()
{
  return GetInstance().m_texture_upload_buffer.get();
}

bool Deko3DDevice::CreateDeviceAndMainSwapChain(std::string_view adapter, CreateFlags create_flags,
                                                const WindowInfo& wi, GPUVSyncMode vsync_mode,
                                                const ExclusiveFullscreenMode* exclusive_fullscreen_mode,
                                                std::optional<bool> exclusive_fullscreen_control, Error* error)
{
  ERROR_LOG("DEKO3D: about to uam_init...");
  uam_init();
  ERROR_LOG("DEKO3D: uam_init done");


  m_render_api = RenderAPI::Deko3D;
  m_features.dual_source_blend = true;
  m_features.per_sample_shading = true;
  m_features.noperspective_interpolation = true;
  m_features.texture_copy_to_self = true;
  m_features.texture_buffers = true;
  m_features.geometry_shaders = true;
  m_features.partial_msaa_resolve = true;
  m_features.shader_cache = true;
  m_features.explicit_present = false;
  m_features.memory_import = false;
  m_features.feedback_loops = false;

  m_max_texture_size = 8192;
  m_max_multisamples = 8;

  if (s_external_dk_device)
  {
    m_device = dk::Device(s_external_dk_device);
    m_owns_device = false;
    INFO_LOG("Deko3DDevice: using external DkDevice from embedder (libretro_deko3d iface)");
  }
  else
  {
    m_device = dk::DeviceMaker{}.setFlags(DkDeviceFlags_DepthZeroToOne | DkDeviceFlags_OriginLowerLeft).setCbDebug(Deko3D_DebugOut).create();
    m_owns_device = true;
  }
  m_queue = dk::QueueMaker{m_device}.setFlags(DkQueueFlags_Graphics).create();

  if (!CreateBuffers() || !CreateCommandBuffers())
  {
    Error::SetStringView(error, "Failed to create deko3d buffers/command buffers");
    return false;
  }

  CreateNullTexture();
  MoveToNextCommandBuffer();

  m_push_buffer = m_general_heap.Alloc(UNIFORM_PUSH_CONSTANTS_SIZE, DK_UNIFORM_BUF_ALIGNMENT);

  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();
  cmdbuf.bindVtxBuffer(0, m_vertex_buffer->GetPointer(), m_vertex_buffer->GetCurrentSize());
  cmdbuf.bindIdxBuffer(DkIdxFormat_Uint16, m_index_buffer->GetPointer());
  cmdbuf.bindUniformBuffer(DkStage_Vertex, 1, m_general_heap.GPUPointer(m_push_buffer), m_push_buffer.size);
  cmdbuf.bindUniformBuffer(DkStage_Fragment, 1, m_general_heap.GPUPointer(m_push_buffer), m_push_buffer.size);
  if (m_features.geometry_shaders)
    cmdbuf.bindUniformBuffer(DkStage_Geometry, 1, m_general_heap.GPUPointer(m_push_buffer), m_push_buffer.size);

  if (!wi.IsSurfaceless() && wi.window_handle != nullptr)
  {
    m_main_swap_chain = Deko3DSwapChain::Create(wi, vsync_mode, error);
    if (!m_main_swap_chain)
      return false;
  }

  return true;
}

void Deko3DDevice::DestroyDevice()
{
  if (m_device)
    WaitForGPUIdle();

  m_main_swap_chain.reset();
  m_null_texture.reset();
  m_texture_upload_buffer.reset();
  m_vertex_buffer.reset();
  m_index_buffer.reset();
  m_uniform_buffer.reset();

  for (auto& res : m_frame_resources)
  {
    for (auto& cb : res.command_buffers)
      cb = {};
  }

  m_general_heap.Destroy();
  m_texture_heap.Destroy();
  m_shader_heap.Destroy();

  if (m_queue)
    m_queue.destroy();
  if (m_device && m_owns_device)
    m_device.destroy();
  m_device = nullptr;
  m_owns_device = false;

  uam_deinit();
}

bool Deko3DDevice::CreateBuffers()
{
  if (!m_general_heap.Create(GENERAL_HEAP_SIZE, DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached,
                             GENERAL_HEAP_MAX_ALLOCS) ||
      !m_texture_heap.Create(TEXTURE_HEAP_SIZE, DkMemBlockFlags_GpuCached | DkMemBlockFlags_Image,
                             TEXTURE_HEAP_MAX_ALLOCS) ||
      !m_shader_heap.Create(SHADER_HEAP_SIZE,
                            DkMemBlockFlags_CpuUncached | DkMemBlockFlags_GpuCached | DkMemBlockFlags_Code,
                            SHADER_HEAP_MAX_ALLOCS))
  {
    return false;
  }

  m_texture_upload_buffer = Deko3DStreamBuffer::Create(TEXTURE_BUFFER_SIZE);
  m_vertex_buffer = Deko3DStreamBuffer::Create(VERTEX_BUFFER_SIZE);
  m_index_buffer = Deko3DStreamBuffer::Create(INDEX_BUFFER_SIZE);
  m_uniform_buffer = Deko3DStreamBuffer::Create(UNIFORM_BUFFER_SIZE);
  return true;
}

bool Deko3DDevice::CreateCommandBuffers()
{
  for (CommandBuffer& res : m_frame_resources)
  {
    for (u32 i = 0; i < COMMAND_BUFFER_TYPES; i++)
    {
      res.command_buffers[i] = dk::CmdBufMaker{m_device}.setCbAddMem(Deko3D_CmdBufAddMem).setUserData(this).create();
      if (!res.command_buffers[i])
        return false;
    }
    res.image_descriptors = m_general_heap.Alloc(
      sizeof(dk::ImageDescriptor) * MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME, DK_IMAGE_DESCRIPTOR_ALIGNMENT);
    res.sampler_descriptors = m_general_heap.Alloc(
      sizeof(dk::SamplerDescriptor) * MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME, DK_SAMPLER_DESCRIPTOR_ALIGNMENT);
  }
  return true;
}

void Deko3DDevice::AddCommandBufferMemory(dk::CmdBuf cmdbuf, size_t min_size)
{
  CommandBuffer& res = m_frame_resources[m_current_frame];
  size_t size = std::max<size_t>(min_size, COMMAND_BUFFER_GROW_MIN);
  Deko3DMemoryHeap::Allocation mem = m_general_heap.Alloc(size, DK_CMDMEM_ALIGNMENT);
  cmdbuf.addMemory(m_general_heap.GetMemBlock(), mem.offset, size);

  int type = (cmdbuf == res.command_buffers[COMMAND_BUFFER_INIT]) ? COMMAND_BUFFER_INIT : COMMAND_BUFFER_REGULAR;
  res.command_memory[type].push_back(mem);
}

dk::CmdBuf Deko3DDevice::GetCurrentCommandBuffer()
{
  return m_frame_resources[m_current_frame].command_buffers[COMMAND_BUFFER_REGULAR];
}

dk::CmdBuf Deko3DDevice::GetCurrentInitCommandBuffer()
{
  CommandBuffer& res = m_frame_resources[m_current_frame];
  res.init_buffer_used = true;
  return res.command_buffers[COMMAND_BUFFER_INIT];
}

void Deko3DDevice::MoveToNextCommandBuffer()
{
  BeginCommandBuffer((m_current_frame + 1) % NUM_COMMAND_BUFFERS);
}

void Deko3DDevice::BeginCommandBuffer(u32 idx)
{
  CommandBuffer& res = m_frame_resources[idx];
  if (res.fence_counter > m_completed_fence_counter)
    WaitForCommandBufferCompletion(idx);

  for (u32 t = 0; t < COMMAND_BUFFER_TYPES; t++)
  {
    auto& mem = res.command_memory[t];
    if (mem.size() > 1)
    {
      for (size_t i = 0; i < mem.size() - 1; i++)
        m_general_heap.Free(mem[i]);
      auto last = mem.back();
      mem.clear();
      mem.push_back(last);
    }
  }

  res.init_buffer_used = false;
  res.fence_counter = m_next_fence_counter++;
  m_current_frame = idx;
  res.next_image_descriptor = 0;
  res.next_sampler_descriptor = 0;

  res.command_buffers[COMMAND_BUFFER_REGULAR].bindImageDescriptorSet(
    m_general_heap.GPUPointer(res.image_descriptors), MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME);
  res.command_buffers[COMMAND_BUFFER_REGULAR].bindSamplerDescriptorSet(
    m_general_heap.GPUPointer(res.sampler_descriptors), MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME);

  m_textures_dirty = (1u << MAX_TEXTURE_SAMPLERS) - 1;
}

void Deko3DDevice::WaitForCommandBufferCompletion(u32 index)
{
  m_frame_resources[index].fence.wait();
  const u64 now = m_frame_resources[index].fence_counter;
  m_completed_fence_counter = now;
  while (!m_cleanup_objects.empty())
  {
    auto& it = m_cleanup_objects.front();
    if (std::get<0>(it) > now)
      break;
    std::get<1>(it).get().Free(std::get<2>(it));
    m_cleanup_objects.pop_front();
  }
}

void Deko3DDevice::WaitForFenceCounter(u64 fence_counter)
{
  if (m_completed_fence_counter >= fence_counter)
    return;

  u32 idx = (m_current_frame + 1) % NUM_COMMAND_BUFFERS;
  while (idx != m_current_frame)
  {
    if (m_frame_resources[idx].fence_counter >= fence_counter)
      break;
    idx = (idx + 1) % NUM_COMMAND_BUFFERS;
  }
  if (idx != m_current_frame)
    WaitForCommandBufferCompletion(idx);
}

void Deko3DDevice::WaitForGPUIdle()
{
  m_queue.waitIdle();
  m_completed_fence_counter = m_next_fence_counter - 1;
  while (!m_cleanup_objects.empty())
  {
    std::get<1>(m_cleanup_objects.front()).get().Free(std::get<2>(m_cleanup_objects.front()));
    m_cleanup_objects.pop_front();
  }
}

void Deko3DDevice::FlushCommands()
{
  m_queue.flush();
}

void Deko3DDevice::SubmitCommandBuffer()
{
  CommandBuffer& res = m_frame_resources[m_current_frame];
  if (res.init_buffer_used)
  {
    auto init_list = res.command_buffers[COMMAND_BUFFER_INIT].finishList();
    m_queue.submitCommands(init_list);
  }
  auto reg_list = res.command_buffers[COMMAND_BUFFER_REGULAR].finishList();
  m_queue.submitCommands(reg_list);
  m_queue.signalFence(res.fence);
  m_queue.flush();
}

void Deko3DDevice::SubmitCommandBuffer(bool wait_for_completion)
{
  const u32 cur = m_current_frame;
  SubmitCommandBuffer();
  MoveToNextCommandBuffer();
  if (wait_for_completion)
    WaitForCommandBufferCompletion(cur);
}

void Deko3DDevice::SubmitCommandBuffer(bool wait_for_completion, const char* reason, ...)
{
  char buf[256];
  std::va_list ap;
  va_start(ap, reason);
  std::vsnprintf(buf, sizeof(buf), reason, ap);
  va_end(ap);
  WARNING_LOG("Executing command buffer due to '{}'", buf);
  SubmitCommandBuffer();
  MoveToNextCommandBuffer();
  if (wait_for_completion)
    WaitForCommandBufferCompletion((m_current_frame + NUM_COMMAND_BUFFERS - 1) % NUM_COMMAND_BUFFERS);
}

void Deko3DDevice::SubmitCommandBuffer(Deko3DSwapChain* present_swap_chain)
{
  CommandBuffer& res = m_frame_resources[m_current_frame];
  if (res.init_buffer_used)
    m_queue.submitCommands(res.command_buffers[COMMAND_BUFFER_INIT].finishList());
  m_queue.submitCommands(res.command_buffers[COMMAND_BUFFER_REGULAR].finishList());
  m_queue.signalFence(res.fence);
  if (present_swap_chain)
    present_swap_chain->PresentImage();
  else
    m_queue.flush();
}

void Deko3DDevice::DeferedFree(Deko3DMemoryHeap& heap, Deko3DMemoryHeap::Allocation alloc)
{
  m_cleanup_objects.emplace_back(GetCurrentFenceCounter(), std::ref(heap), alloc);
}

void Deko3DDevice::CreateNullTexture()
{
  m_null_texture =
    Deko3DTexture::Create(1, 1, 1, 1, 1, GPUTexture::Type::RenderTarget, GPUTextureFormat::RGBA8, 0);
  if (m_null_texture)
  {
    u32 white = 0xFFFFFFFFu;
    m_null_texture->Update(0, 0, 1, 1, &white, 4);
  }
}


void Deko3DDevice::UnbindPipeline(Deko3DPipeline* pipeline)
{
  if (m_current_pipeline == pipeline)
    m_current_pipeline = nullptr;
}

void Deko3DDevice::UnbindTexture(Deko3DTexture* tex)
{
  for (u32 i = 0; i < MAX_TEXTURE_SAMPLERS; i++)
  {
    if (m_current_textures[i] == tex)
    {
      m_current_textures[i] = m_null_texture.get();
      m_textures_dirty |= 1u << i;
    }
  }

  if (tex && tex->IsRenderTarget())
  {
    for (u32 i = 0; i < m_num_current_render_targets; i++)
    {
      if (m_current_render_targets[i] == tex)
      {
        SetRenderTargets(nullptr, 0, m_current_depth_target);
        break;
      }
    }
  }
  else if (tex && tex->IsDepthStencil())
  {
    if (m_current_depth_target == tex)
      SetRenderTargets(nullptr, 0, nullptr);
  }
}

void Deko3DDevice::UnbindTextureBuffer(Deko3DTextureBuffer* buffer)
{
  if (m_current_texture_buffer == buffer)
  {
    m_current_texture_buffer = nullptr;
    m_textures_dirty |= 1u << TEXTURE_BUFFER_SLOT;
  }
}

void Deko3DDevice::UnbindTextureSampler(Deko3DSampler* sampler)
{
  for (u32 i = 0; i < MAX_TEXTURE_SAMPLERS; i++)
  {
    if (m_current_samplers[i] == sampler)
    {
      m_current_samplers[i] = nullptr;
      m_textures_dirty |= 1u << i;
    }
  }
}


std::string Deko3DDevice::GetDriverInfo() const
{
  return "Deko3D";
}

u16 Deko3DDevice::GetShaderCacheVersion() const
{
  return (BoolToUInt16(m_features.dual_source_blend) << 15) | (BoolToUInt16(m_features.framebuffer_fetch) << 14) |
         (BoolToUInt16(m_features.texture_buffers) << 13) |
         (BoolToUInt16(m_features.texture_buffers_emulated_with_ssbo) << 12) |
         (BoolToUInt16(m_features.feedback_loops) << 11) | (BoolToUInt16(m_features.raster_order_views) << 10);
}

s32 Deko3DDevice::IsRenderTargetBound(const GPUTexture* tex) const
{
  for (u32 i = 0; i < m_num_current_render_targets; i++)
  {
    if (m_current_render_targets[i] == tex)
      return static_cast<s32>(i);
  }
  return -1;
}

void Deko3DDevice::CommitClear(dk::CmdBuf command_buffer, Deko3DTexture* tex)
{
  if (tex->GetState() == GPUTexture::State::Dirty)
    return;

  std::array<GPUTexture*, MAX_RENDER_TARGETS> restore_rts{};
  for (u32 i = 0; i < m_num_current_render_targets; i++)
    restore_rts[i] = m_current_render_targets[i];
  const u32 restore_rt_num = m_num_current_render_targets;
  GPUTexture* const restore_depth_rt = m_current_depth_target;

  tex->SetBarrierCounter(m_barrier_counter);

  dk::ImageView view{tex->GetImage()};
  if (tex->IsDepthStencil())
  {
    command_buffer.bindRenderTargets({}, &view);
    m_num_current_render_targets = 0;
    m_current_depth_target = tex;
  }
  else
  {
    command_buffer.bindRenderTargets({&view});
    m_num_current_render_targets = 1;
    m_current_render_targets[0] = tex;
    m_current_depth_target = nullptr;
  }

  if (tex->GetState() == GPUTexture::State::Cleared)
  {
    GSVector4i restore_rect = m_last_scissor;
    SetScissor(GSVector4i::cxpr(0, 0, tex->GetWidth(), tex->GetHeight()));

    if (tex->IsDepthStencil())
    {
      command_buffer.clearDepthStencil(true, tex->GetClearDepth(), 0xFF, 0);
    }
    else
    {
      GPUPipeline::BlendState blend_state = m_last_blend_state;
      const u32 restore_write_mask = blend_state.write_mask;
      blend_state.write_mask = 0xF;
      ApplyBlendState(blend_state);

      const auto color = tex->GetUNormClearColor();
      command_buffer.clearColor(0, DkColorMask_RGBA, color[0], color[1], color[2], color[3]);

      blend_state.write_mask = restore_write_mask;
      ApplyBlendState(blend_state);
    }

    SetScissor(restore_rect);
  }
  else // Invalidated
  {
    tex->MakeReadyForSampling();
    if (tex->IsDepthStencil())
      command_buffer.discardDepthStencil();
    else
      command_buffer.discardColor(0);
  }

  tex->SetState(GPUTexture::State::Dirty);

  SetRenderTargets(restore_rts.data(), restore_rt_num, restore_depth_rt);
}

void Deko3DDevice::CommitRTClearInFB(Deko3DTexture* tex, u32 idx)
{
  dk::CmdBuf command_buffer = GetCurrentCommandBuffer();

  switch (tex->GetState())
  {
    case GPUTexture::State::Invalidated:
    {
      tex->MakeReadyForSampling();
      if (tex->IsDepthStencil())
        command_buffer.discardDepthStencil();
      else
        command_buffer.discardColor(idx);
      tex->SetState(GPUTexture::State::Dirty);
      break;
    }

    case GPUTexture::State::Cleared:
    {
      const auto color = tex->GetUNormClearColor();
      GSVector4i restore_rect = m_last_scissor;
      SetScissor(GSVector4i::cxpr(0, 0, tex->GetWidth(), tex->GetHeight()));

      if (tex->IsDepthStencil())
      {
        command_buffer.clearDepthStencil(true, tex->GetClearDepth(), 0xFF, 0);
      }
      else
      {
        GPUPipeline::BlendState blend_state = m_last_blend_state;
        const u32 restore_write_mask = blend_state.write_mask;
        blend_state.write_mask = 0xF;
        ApplyBlendState(blend_state);

        command_buffer.clearColor(idx, DkColorMask_RGBA, color[0], color[1], color[2], color[3]);

        blend_state.write_mask = restore_write_mask;
        ApplyBlendState(blend_state);
      }

      SetScissor(restore_rect);
      tex->SetState(GPUTexture::State::Dirty);
      break;
    }

    case GPUTexture::State::Dirty:
      break;

    default:
      UnreachableCode();
      break;
  }
}

void Deko3DDevice::ClearRenderTarget(GPUTexture* t, u32 c)
{
  GPUDevice::ClearRenderTarget(t, c);
  if (const s32 idx = IsRenderTargetBound(t); idx >= 0)
    CommitRTClearInFB(static_cast<Deko3DTexture*>(t), static_cast<u32>(idx));
}

void Deko3DDevice::ClearDepth(GPUTexture* t, float d)
{
  GPUDevice::ClearDepth(t, d);
  if (m_current_depth_target == t)
    CommitRTClearInFB(static_cast<Deko3DTexture*>(t), 0);
}

void Deko3DDevice::InvalidateRenderTarget(GPUTexture* t)
{
  GPUDevice::InvalidateRenderTarget(t);
  if (t->IsRenderTarget())
  {
    if (const s32 idx = IsRenderTargetBound(t); idx >= 0)
      CommitRTClearInFB(static_cast<Deko3DTexture*>(t), static_cast<u32>(idx));
  }
  else
  {
    DebugAssert(t->IsDepthStencil());
    if (m_current_depth_target == t)
      CommitRTClearInFB(static_cast<Deko3DTexture*>(t), 0);
  }
}

std::unique_ptr<GPUSwapChain> Deko3DDevice::CreateSwapChain(const WindowInfo& wi, GPUVSyncMode vsync_mode,
                                                            const ExclusiveFullscreenMode*, std::optional<bool>,
                                                            Error* error)
{
  return Deko3DSwapChain::Create(wi, vsync_mode, error);
}

std::unique_ptr<GPUTexture> Deko3DDevice::CreateTexture(u32 width, u32 height, u32 layers, u32 levels, u32 samples,
                                                        GPUTexture::Type type, GPUTextureFormat format,
                                                        GPUTexture::Flags flags, const void* data, u32 data_stride,
                                                        Error* error)
{
  u32 dk_flags = 0;
  if (type == GPUTexture::Type::RenderTarget || type == GPUTexture::Type::DepthStencil)
    dk_flags |= DkImageFlags_UsageRender | DkImageFlags_HwCompression;

  auto tex = Deko3DTexture::Create(width, height, layers, levels, samples, type, format, dk_flags);
  if (!tex)
  {
    Error::SetStringView(error, "Deko3DTexture::Create failed");
    return nullptr;
  }
  if (data)
    tex->Update(0, 0, width, height, data, data_stride);
  return tex;
}

std::unique_ptr<GPUSampler> Deko3DDevice::CreateSampler(const GPUSampler::Config& config, Error* error)
{
  static constexpr std::array<DkWrapMode, static_cast<u8>(GPUSampler::AddressMode::MaxCount)> ta = {{
    DkWrapMode_Repeat,
    DkWrapMode_ClampToEdge,
    DkWrapMode_ClampToBorder,
    DkWrapMode_MirroredRepeat,
  }};

  static constexpr std::array<DkFilter, static_cast<u8>(GPUSampler::Filter::MaxCount)> filter = {
    {DkFilter_Nearest, DkFilter_Linear}};
  static constexpr std::array<DkMipFilter, static_cast<u8>(GPUSampler::Filter::MaxCount)> mip_filter = {
    {DkMipFilter_Nearest, DkMipFilter_Linear}};

  dk::Sampler sampler;
  sampler.setFilter(filter[static_cast<u8>(config.min_filter.GetValue())],
                    filter[static_cast<u8>(config.mag_filter.GetValue())],
                    mip_filter[static_cast<u8>(config.mip_filter.GetValue())]);
  sampler.setWrapMode(ta[static_cast<u8>(config.address_u.GetValue())],
                      ta[static_cast<u8>(config.address_v.GetValue())],
                      ta[static_cast<u8>(config.address_w.GetValue())]);
  sampler.setLodClamp(static_cast<float>(config.min_lod), static_cast<float>(config.max_lod));
  sampler.setBorderColor(config.GetBorderRed(), config.GetBorderGreen(), config.GetBorderBlue(),
                         config.GetBorderAlpha());
  sampler.setMaxAnisotropy(static_cast<float>(config.anisotropy.GetValue()));

  dk::SamplerDescriptor descriptor;
  descriptor.initialize(sampler);

  return std::unique_ptr<Deko3DSampler>(new Deko3DSampler(descriptor));
}

std::unique_ptr<GPUTextureBuffer> Deko3DDevice::CreateTextureBuffer(GPUTextureBuffer::Format format,
                                                                   u32 size_in_elements, Error* error)
{
  const u32 buffer_size = GPUTextureBuffer::GetElementSize(format) * size_in_elements;

  static constexpr std::array<DkImageFormat, static_cast<u8>(GPUTextureBuffer::Format::MaxCount)> format_mapping = {{
    DkImageFormat_R16_Uint,
  }};

  std::unique_ptr<Deko3DStreamBuffer> buffer = Deko3DStreamBuffer::Create(buffer_size);
  if (!buffer)
  {
    Error::SetStringView(error, "Deko3DStreamBuffer::Create failed");
    return nullptr;
  }

  dk::ImageLayout layout;
  dk::ImageLayoutMaker{m_device}
    .setType(DkImageType_Buffer)
    .setDimensions(size_in_elements)
    .setFormat(format_mapping[static_cast<u8>(format)])
    .initialize(layout);

  return std::unique_ptr<GPUTextureBuffer>(
    new Deko3DTextureBuffer(format, size_in_elements, std::move(buffer), layout));
}

std::unique_ptr<GPUDownloadTexture> Deko3DDevice::CreateDownloadTexture(u32 width, u32 height, GPUTextureFormat format,
                                                                        Error* error)
{
  return Deko3DDownloadTexture::Create(width, height, format, nullptr, 0, 0);
}

std::unique_ptr<GPUDownloadTexture> Deko3DDevice::CreateDownloadTexture(u32 width, u32 height, GPUTextureFormat format,
                                                                        void* memory, size_t memory_size,
                                                                        u32 memory_stride, Error* error)
{
  return Deko3DDownloadTexture::Create(width, height, format, memory, memory_size, memory_stride);
}

bool Deko3DDevice::SupportsTextureFormat(GPUTextureFormat format) const
{
  return Deko3DTextureFormatSupported(format);
}

void Deko3DDevice::CopyTextureRegion(GPUTexture* dst, u32 dst_x, u32 dst_y, u32 dst_layer, u32 dst_level,
                                     GPUTexture* src, u32 src_x, u32 src_y, u32 src_layer, u32 src_level,
                                     u32 width, u32 height)
{
  Deko3DTexture* const S = static_cast<Deko3DTexture*>(src);
  Deko3DTexture* const D = static_cast<Deko3DTexture*>(dst);

  dk::CmdBuf command_buffer = GetCurrentCommandBuffer();

  if (S->GetState() == GPUTexture::State::Cleared)
  {
    if (D->IsRenderTargetOrDepthStencil())
    {
      if (dst_level == 0 && dst_x == 0 && dst_y == 0 && width == D->GetWidth() && height == D->GetHeight())
      {
        if (S->IsDepthStencil())
          D->SetClearDepth(S->GetClearDepth());
        else
          D->SetClearColor(S->GetClearColor());
        return;
      }

      if (D->GetState() == GPUTexture::State::Cleared)
      {
        if (D->IsDepthStencil())
        {
          if (D->GetClearDepth() == S->GetClearDepth())
            return;
        }
        else
        {
          if (D->GetClearColor() == S->GetClearColor())
            return;
        }
      }
    }
    CommitClear(command_buffer, S);
  }

  if (D->GetState() == GPUTexture::State::Cleared &&
      (dst_level != 0 || dst_x != 0 || dst_y != 0 || width != D->GetWidth() || height != D->GetHeight()))
  {
    CommitClear(command_buffer, D);
  }


  dk::ImageView src_view{S->GetImage()};
  src_view.setMipLevels(src_level);
  dk::ImageView dst_view{D->GetImage()};
  dst_view.setMipLevels(dst_level);
  command_buffer.copyImage(src_view, {src_x, src_y, src_layer, width, height, 1}, dst_view,
                           {dst_x, dst_y, dst_layer, width, height, 1});

  GPUDevice::GetStatistics().num_copies++;
  D->SetState(GPUTexture::State::Dirty);
}

void Deko3DDevice::ResolveTextureRegion(GPUTexture* dst, u32 dst_x, u32 dst_y, u32 dst_layer, u32 dst_level,
                                        GPUTexture* src, u32 src_x, u32 src_y, u32 width, u32 height)
{
  DebugAssert((src_x + width) <= src->GetWidth());
  DebugAssert((src_y + height) <= src->GetHeight());
  DebugAssert(src->IsMultisampled());
  DebugAssert(dst_level < dst->GetLevels() && dst_layer < dst->GetLayers());
  DebugAssert((dst_x + width) <= dst->GetMipWidth(dst_level));
  DebugAssert((dst_y + height) <= dst->GetMipHeight(dst_level));
  DebugAssert(!dst->IsMultisampled() && src->IsMultisampled());

  GPUDevice::GetStatistics().num_copies++;

  Deko3DTexture* D = static_cast<Deko3DTexture*>(dst);
  Deko3DTexture* S = static_cast<Deko3DTexture*>(src);
  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();


  if (S->GetState() == GPUTexture::State::Cleared)
    CommitClear(cmdbuf, S);
  if (D->IsRenderTargetOrDepthStencil() && D->GetState() == GPUTexture::State::Cleared)
  {
    if (width < dst->GetWidth() || height < dst->GetHeight())
      CommitClear(cmdbuf, D);
    else
      D->SetState(GPUTexture::State::Dirty);
  }

  dk::ImageView src_view{S->GetImage()};
  dk::ImageView dst_view{D->GetImage()};

  cmdbuf.blitImage(src_view, {src_x, src_y, 0, width, height, 1}, dst_view,
                   {dst_x, dst_y, dst_layer, width, height, 1}, DkBlitFlag_FilterLinear);
}

#ifdef ENABLE_GPU_OBJECT_NAMES
void Deko3DDevice::PushDebugGroup(const char*) {}
void Deko3DDevice::PopDebugGroup() {}
void Deko3DDevice::InsertDebugMessage(const char*) {}
#endif

void Deko3DDevice::MapVertexBuffer(u32 vertex_size, u32 vertex_count, void** map_ptr, u32* map_space,
                                   u32* map_base_vertex)
{
  const u32 req = vertex_size * vertex_count;
  if (!m_vertex_buffer->ReserveMemory(req, vertex_size))
  {
    SubmitCommandBuffer(false, "out of vertex space");
    if (!m_vertex_buffer->ReserveMemory(req, vertex_size))
      Panic("Failed to allocate vertex space");
  }
  *map_ptr = m_vertex_buffer->GetCurrentHostPointer();
  *map_space = m_vertex_buffer->GetCurrentSpace() / vertex_size;
  *map_base_vertex = m_vertex_buffer->GetCurrentOffset() / vertex_size;
}

void Deko3DDevice::UnmapVertexBuffer(u32 vertex_size, u32 vertex_count)
{
  m_vertex_buffer->CommitMemory(vertex_size * vertex_count);
}

void Deko3DDevice::MapIndexBuffer(u32 index_count, DrawIndex** map_ptr, u32* map_space, u32* map_base_index)
{
  const u32 req = sizeof(DrawIndex) * index_count;
  if (!m_index_buffer->ReserveMemory(req, sizeof(DrawIndex)))
  {
    SubmitCommandBuffer(false, "out of index space");
    if (!m_index_buffer->ReserveMemory(req, sizeof(DrawIndex)))
      Panic("Failed to allocate index space");
  }
  *map_ptr = reinterpret_cast<DrawIndex*>(m_index_buffer->GetCurrentHostPointer());
  *map_space = m_index_buffer->GetCurrentSpace() / sizeof(DrawIndex);
  *map_base_index = m_index_buffer->GetCurrentOffset() / sizeof(DrawIndex);
}

void Deko3DDevice::UnmapIndexBuffer(u32 used_index_count)
{
  m_index_buffer->CommitMemory(sizeof(DrawIndex) * used_index_count);
}

void* Deko3DDevice::MapUniformBuffer(u32 size)
{
  const u32 used = Common::AlignUpPow2(size, DK_UNIFORM_BUF_ALIGNMENT);
  if (!m_uniform_buffer->ReserveMemory(used + MAX_UNIFORM_BUFFER_SIZE, DK_UNIFORM_BUF_ALIGNMENT))
  {
    SubmitCommandBuffer(false, "out of uniform space");
    if (!m_uniform_buffer->ReserveMemory(used + MAX_UNIFORM_BUFFER_SIZE, DK_UNIFORM_BUF_ALIGNMENT))
      Panic("Failed to allocate uniform space.");
  }
  return m_uniform_buffer->GetCurrentHostPointer();
}

void Deko3DDevice::UnmapUniformBuffer(u32 size)
{
  DkGpuAddr addr = m_uniform_buffer->GetCurrentPointer();
  m_uniform_buffer->CommitMemory(size);
  dk::CmdBuf cmd = GetCurrentCommandBuffer();
  cmd.bindUniformBuffer(DkStage_Vertex, 0, addr, size);
  cmd.bindUniformBuffer(DkStage_Fragment, 0, addr, size);
}

void Deko3DDevice::PushUniformBuffer(const void* data, u32 data_size)
{
  DebugAssert(data_size <= UNIFORM_PUSH_CONSTANTS_SIZE);
  dk::CmdBuf cmd = GetCurrentCommandBuffer();
  cmd.pushConstants(m_general_heap.GPUPointer(m_push_buffer), m_push_buffer.size, 0, data_size, data);
}

void Deko3DDevice::PrepareTextures()
{
  if (!m_textures_dirty)
    return;

  const GPUPipeline::Layout layout = m_current_pipeline->GetLayout();
  const bool has_texture_buffer = LayoutHasTextureBuffer(layout);
  u32 textures_dirty = m_textures_dirty;

  if (GetActiveTexturesForLayout(layout) > 1)
  {
    m_textures_dirty = 0;
  }
  else
  {
    const u32 used_mask = has_texture_buffer ? (1u | (1u << TEXTURE_BUFFER_SLOT)) : 1u;
    textures_dirty &= used_mask;
    m_textures_dirty &= ~used_mask;
    if (textures_dirty == 0)
      return;
  }

  CommandBuffer& frame_resources = m_frame_resources[m_current_frame];
  dk::ImageDescriptor* image_descriptors =
    m_general_heap.CPUPointer<dk::ImageDescriptor>(frame_resources.image_descriptors);
  dk::SamplerDescriptor* sampler_descriptors =
    m_general_heap.CPUPointer<dk::SamplerDescriptor>(frame_resources.sampler_descriptors);

  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();

  std::array<DkResHandle, GPUDevice::MAX_TEXTURE_SAMPLERS> handles{};

  const u32 first_dirty = CountTrailingZeros(textures_dirty);
  const u32 last_dirty = 31u - CountLeadingZeros(textures_dirty);

  Assert(last_dirty < MAX_TEXTURE_SAMPLERS);

  for (u32 i = first_dirty; i <= last_dirty; i++)
  {
    if (has_texture_buffer && i == TEXTURE_BUFFER_SLOT)
    {
      Deko3DTextureBuffer* texbuf = m_current_texture_buffer;
      if (!texbuf)
        continue;

      if (texbuf->GetDescriptorFence() != GetCurrentFenceCounter())
      {
        u32 idx = frame_resources.next_image_descriptor++;
        AssertMsg(idx < MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME, "Out of image descriptors");
        dk::ImageView view{texbuf->GetImage()};
        image_descriptors[idx].initialize(view);
        texbuf->setDescriptorIdx(idx);
        texbuf->SetDescriptorFence(GetCurrentFenceCounter());
      }
      handles[i] = dkMakeImageHandle(texbuf->GetDescriptorIdx());
      continue;
    }

    Deko3DTexture* texture = m_current_textures[i];
    if (!texture)
    {
      continue;
    }

    bool tex_repop = false, smp_repop = false;
    if (texture->GetDescriptorFence() != GetCurrentFenceCounter())
    {
      u32 idx = frame_resources.next_image_descriptor++;
      AssertMsg(idx < MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME, "Out of image descriptors");
      std::memcpy(&image_descriptors[idx], &texture->GetDescriptor(), sizeof(dk::ImageDescriptor));
      texture->setDescriptorIdx(idx);
      texture->SetDescriptorFence(GetCurrentFenceCounter());
      tex_repop = true;
    }

    Deko3DSampler* sampler = m_current_samplers[i];
    DebugAssert(sampler);
    if (sampler->GetDescriptorFence() != GetCurrentFenceCounter())
    {
      u32 idx = frame_resources.next_sampler_descriptor++;
      AssertMsg(idx < MAX_COMBINED_IMAGE_SAMPLER_DESCRIPTORS_PER_FRAME, "Out of sampler descriptors");
      std::memcpy(&sampler_descriptors[idx], &sampler->GetDescriptor(), sizeof(dk::SamplerDescriptor));
      sampler->setDescriptorIdx(idx);
      sampler->SetDescriptorFence(GetCurrentFenceCounter());
      smp_repop = true;
    }

    handles[i] = dkMakeTextureHandle(texture->GetDescriptorIdx(), sampler->GetDescriptorIdx());
  }

  cmdbuf.bindTextures(DkStage_Fragment, first_dirty,
                      dk::detail::ArrayProxy<const u32>(last_dirty - first_dirty + 1, &handles[first_dirty]));
}

void Deko3DDevice::SetRenderTargets(GPUTexture* const* rts, u32 num_rts, GPUTexture* ds,
                                    GPUPipeline::RenderPassFlag /*flags*/)
{
  bool changed = (m_num_current_render_targets != num_rts || m_current_depth_target != ds);
  bool needs_ds_clear = (ds && ds->IsClearedOrInvalidated());
  bool needs_rt_clear = false;

  dk::CmdBuf command_buffer = GetCurrentCommandBuffer();

  m_current_depth_target = static_cast<Deko3DTexture*>(ds);
  if (m_current_depth_target)
    m_current_depth_target->SetBarrierCounter(m_barrier_counter);

  for (u32 i = 0; i < num_rts; i++)
  {
    Deko3DTexture* const dt = static_cast<Deko3DTexture*>(rts[i]);
    changed |= (m_current_render_targets[i] != dt);
    m_current_render_targets[i] = dt;
    needs_rt_clear |= dt->IsClearedOrInvalidated();
    dt->SetBarrierCounter(m_barrier_counter);
  }
  for (u32 i = num_rts; i < m_num_current_render_targets; i++)
    m_current_render_targets[i] = nullptr;
  m_num_current_render_targets = num_rts;

  if (changed)
  {
    GPUDevice::GetStatistics().num_render_passes++;

    DkImageView color_targets[MAX_RENDER_TARGETS];
    const DkImageView* color_target_ptrs[MAX_RENDER_TARGETS] = {nullptr};
    for (u32 i = 0; i < num_rts; i++)
    {
      color_targets[i] = dk::ImageView{static_cast<Deko3DTexture*>(rts[i])->GetImage()};
      color_target_ptrs[i] = &color_targets[i];
    }

    DkImageView depth_target;
    if (ds)
      depth_target = dk::ImageView{static_cast<Deko3DTexture*>(ds)->GetImage()};

    command_buffer.bindRenderTargets(dk::detail::ArrayProxy<const DkImageView* const>(num_rts, color_target_ptrs),
                                     ds ? &depth_target : nullptr);

    {
      u32 rt_samples = 1;
      if (num_rts > 0)
        rt_samples = rts[0]->GetSamples();
      else if (ds)
        rt_samples = ds->GetSamples();
      const DkMsMode ms_mode = static_cast<DkMsMode>(__builtin_ctz(rt_samples));
      dk::MultisampleState ms;
      ms.setMode(ms_mode).setRasterizerMode(ms_mode);

      if (ms_mode >= DkMsMode_2x)
      {
        static constexpr std::array<DkSampleLocation, 4> kLocations4x = {{
          {-2.0f / 16.0f, -6.0f / 16.0f},
          { 6.0f / 16.0f, -2.0f / 16.0f},
          {-6.0f / 16.0f,  2.0f / 16.0f},
          { 2.0f / 16.0f,  6.0f / 16.0f},
        }};
        u32 count = (ms_mode >= DkMsMode_4x) ? 4 : 2;
        ms.setLocations(dk::detail::ArrayProxy<const DkSampleLocation>(count, &kLocations4x[0]));
      }

      command_buffer.bindMultisampleState(ms);
    }
  }

  if (needs_rt_clear)
  {
    for (u32 i = 0; i < num_rts; i++)
    {
      Deko3DTexture* const dt = static_cast<Deko3DTexture*>(rts[i]);
      if (dt->IsClearedOrInvalidated())
        CommitRTClearInFB(dt, i);
    }
  }

  if (needs_ds_clear)
    CommitRTClearInFB(static_cast<Deko3DTexture*>(ds), 0);
}

void Deko3DDevice::SetTextureSampler(u32 slot, GPUTexture* texture, GPUSampler* sampler)
{
  Deko3DTexture* T = texture ? static_cast<Deko3DTexture*>(texture) : m_null_texture.get();
  Deko3DSampler* S = static_cast<Deko3DSampler*>(sampler ? sampler : m_nearest_sampler);
  if (m_current_textures[slot] != T || m_current_samplers[slot] != S)
  {
    m_current_textures[slot] = T;
    m_current_samplers[slot] = S;
  }

  if (texture)
    CommitClear(GetCurrentCommandBuffer(), T);

  m_textures_dirty |= 1u << slot;
}

void Deko3DDevice::SetTextureBuffer(GPUTextureBuffer* buffer)
{
  if (m_current_texture_buffer == buffer)
    return;

  m_current_texture_buffer = static_cast<Deko3DTextureBuffer*>(buffer);
  m_textures_dirty |= 1u << TEXTURE_BUFFER_SLOT;
}

void Deko3DDevice::SetViewport(const GSVector4i rc)
{
  if (m_last_viewport.eq(rc))
    return;
  m_last_viewport = rc;
  UpdateViewport();
}

void Deko3DDevice::SetScissor(const GSVector4i rc)
{
  if (m_last_scissor.eq(rc))
    return;
  m_last_scissor = rc;
  UpdateScissor();
}

void Deko3DDevice::UpdateViewport()
{
  dk::CmdBuf cmd = GetCurrentCommandBuffer();
  DkViewport vp{static_cast<float>(m_last_viewport.left),
                static_cast<float>(m_last_viewport.top),
                static_cast<float>(m_last_viewport.width()),
                static_cast<float>(m_last_viewport.height()),
                0.0f,
                1.0f};
  cmd.setViewports(0, {vp});
}

void Deko3DDevice::UpdateScissor()
{
  dk::CmdBuf cmd = GetCurrentCommandBuffer();
  DkScissor sc;
  sc.x = static_cast<u32>(m_last_scissor.left);
  sc.y = static_cast<u32>(m_last_scissor.top);
  sc.width = static_cast<u32>(m_last_scissor.width());
  sc.height = static_cast<u32>(m_last_scissor.height());
  cmd.setScissors(0, {sc});
}

void Deko3DDevice::Draw(u32 vertex_count, u32 base_vertex)
{
  PrepareTextures();
  GPUDevice::GetStatistics().num_draws++;
  GetCurrentCommandBuffer().draw(m_current_pipeline->GetTopology(), vertex_count, 1, base_vertex, 0);
}

void Deko3DDevice::DrawWithPushConstants(u32 vertex_count, u32 base_vertex, const void* push_constants,
                                         u32 push_constants_size)
{
  PushUniformBuffer(push_constants, push_constants_size);
  Draw(vertex_count, base_vertex);
}

void Deko3DDevice::DrawIndexed(u32 index_count, u32 base_index, u32 base_vertex)
{
  PrepareTextures();
  GPUDevice::GetStatistics().num_draws++;
  GetCurrentCommandBuffer().drawIndexed(m_current_pipeline->GetTopology(), index_count, 1, base_index, base_vertex, 0);
}

void Deko3DDevice::DrawIndexedWithPushConstants(u32 index_count, u32 base_index, u32 base_vertex,
                                                const void* push_constants, u32 push_constants_size)
{
  PushUniformBuffer(push_constants, push_constants_size);
  DrawIndexed(index_count, base_index, base_vertex);
}

void Deko3DDevice::Dispatch(u32, u32, u32, u32, u32, u32) {}

GPUPresentResult Deko3DDevice::BeginPresent(GPUSwapChain* swap_chain, u32 clear_color)
{
  if (!swap_chain)
    return GPUPresentResult::SkipPresent;

  auto* sc = static_cast<Deko3DSwapChain*>(swap_chain);
  sc->AcquireNextImage();
  sc->ReleaseImage();

  Deko3DTexture* image = sc->GetCurrentImage();
  ClearRenderTarget(image, clear_color);
  GPUTexture* rts[1] = {image};
  SetRenderTargets(rts, 1, nullptr);
  SetScissor(GSVector4i(0, 0, image->GetWidth(), image->GetHeight()));
  SetViewport(GSVector4i(0, 0, image->GetWidth(), image->GetHeight()));
  return GPUPresentResult::OK;
}

void Deko3DDevice::EndPresent(GPUSwapChain* swap_chain, bool, u64)
{
  SubmitCommandBuffer(static_cast<Deko3DSwapChain*>(swap_chain));
  MoveToNextCommandBuffer();
  TrimTexturePool();
}

void Deko3DDevice::SubmitPresent(GPUSwapChain*) {}

bool Deko3DDevice::SetGPUTimingEnabled(bool) { return false; }
float Deko3DDevice::GetAndResetAccumulatedGPUTime() { return 0.0f; }


Deko3DSwapChain::Deko3DSwapChain(const WindowInfo& wi, GPUVSyncMode vsync_mode, dk::Swapchain swapchain,
                                 std::array<std::unique_ptr<Deko3DTexture>, NUM_SWAPCHAIN_IMAGES>& images)
  : GPUSwapChain(wi, vsync_mode), m_swapchain(swapchain), m_images(std::move(images))
{
}

Deko3DSwapChain::~Deko3DSwapChain()
{
  if (m_swapchain)
    m_swapchain.destroy();
  for (auto& img : m_images)
  {
    if (img)
      img->Destroy(false);
  }
}

std::unique_ptr<Deko3DSwapChain> Deko3DSwapChain::Create(const WindowInfo& wi, GPUVSyncMode vsync_mode, Error* error)
{
  auto& dev = Deko3DDevice::GetInstance();

  std::array<std::unique_ptr<Deko3DTexture>, NUM_SWAPCHAIN_IMAGES> images;
  std::array<const DkImage*, NUM_SWAPCHAIN_IMAGES> dk_images;
  for (size_t i = 0; i < NUM_SWAPCHAIN_IMAGES; i++)
  {
    images[i] = Deko3DTexture::Create(wi.surface_width, wi.surface_height, 1, 1, 1, GPUTexture::Type::RenderTarget,
                                      GPUTextureFormat::RGBA8,
                                      DkImageFlags_UsageRender | DkImageFlags_UsagePresent | DkImageFlags_HwCompression);
    if (!images[i])
    {
      Error::SetStringView(error, "Failed to create swap chain image");
      return nullptr;
    }
    dk_images[i] = &images[i]->GetImage();
  }

  dk::Swapchain sc = dk::SwapchainMaker{dev.GetDkDevice(), wi.window_handle, dk_images}.create();
  return std::unique_ptr<Deko3DSwapChain>(new Deko3DSwapChain(wi, vsync_mode, sc, images));
}

void Deko3DSwapChain::AcquireNextImage()
{
  m_current_slot = Deko3DDevice::GetInstance().GetDkQueue().acquireImage(m_swapchain);
}

void Deko3DSwapChain::PresentImage()
{
  Deko3DDevice::GetInstance().GetDkQueue().presentImage(m_swapchain, m_current_slot);
}

void Deko3DSwapChain::ReleaseImage() {}

bool Deko3DSwapChain::ResizeBuffers(u32 new_width, u32 new_height, Error* error)
{
  m_window_info.surface_width = new_width;
  m_window_info.surface_height = new_height;
  return true;
}

bool Deko3DSwapChain::SetVSyncMode(GPUVSyncMode mode, Error* error)
{
  m_vsync_mode = mode;
  return true;
}
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_device.h
cat > 'src/util/deko3d_device.h' <<'PATCHEND'
// SPDX-FileCopyrightText: 2019-2024 Connor McLaughlin <stenzek@gmail.com>
// SPDX-License-Identifier: CC-BY-NC-ND-4.0

#pragma once

#include "gpu_device.h"

#include "deko3d_memory_heap.h"

#include <array>
#include <atomic>
#include <deque>
#include <memory>
#include <tuple>
#include <vector>

#include <deko3d.hpp>

class Deko3DPipeline;
class Deko3DSampler;
class Deko3DStreamBuffer;
class Deko3DSwapChain;
class Deko3DTexture;
class Deko3DTextureBuffer;

class Deko3DDevice final : public GPUDevice
{
  friend Deko3DTexture;
  friend Deko3DTextureBuffer;

public:
  enum : u32
  {
    NUM_COMMAND_BUFFERS = 3,
    COMMAND_BUFFER_INIT = 0,
    COMMAND_BUFFER_REGULAR = 1,
    COMMAND_BUFFER_TYPES = 2,
  };

  Deko3DDevice();
  ~Deko3DDevice() override;

  ALWAYS_INLINE static Deko3DDevice& GetInstance() { return *static_cast<Deko3DDevice*>(g_gpu_device.get()); }
  static Deko3DStreamBuffer* GetTextureUploadBuffer();

  ALWAYS_INLINE dk::Device& GetDkDevice() { return m_device; }
  ALWAYS_INLINE dk::Queue& GetDkQueue() { return m_queue; }

  static void SetExternalDevice(DkDevice device);

  ALWAYS_INLINE Deko3DMemoryHeap& GetGeneralHeap() { return m_general_heap; }
  ALWAYS_INLINE Deko3DMemoryHeap& GetTextureHeap() { return m_texture_heap; }
  ALWAYS_INLINE Deko3DMemoryHeap& GetShaderHeap() { return m_shader_heap; }

  ALWAYS_INLINE u32 GetCurrentFrameIndex() const { return m_current_frame; }
  ALWAYS_INLINE DkFence* GetFrameFence(u32 idx) { return &m_frame_resources[idx].fence; }
  ALWAYS_INLINE DkFence* GetReleaseFence(u32 idx) { return &m_frame_resources[idx].release_fence; }
  ALWAYS_INLINE bool IsReleaseFenceValid(u32 idx) const { return m_frame_resources[idx].release_fence_valid; }
  ALWAYS_INLINE void MarkReleaseFenceValid(u32 idx) { m_frame_resources[idx].release_fence_valid = true; }
  ALWAYS_INLINE u64 GetCurrentFenceCounter() const { return m_next_fence_counter; }
  ALWAYS_INLINE u64 GetCompletedFenceCounter() const { return m_completed_fence_counter; }
  ALWAYS_INLINE u64 GetCurrentBarrierCounter() const { return m_barrier_counter; }
  ALWAYS_INLINE void IncreaseBarrierCounter() { m_barrier_counter++; }

  void WaitForFenceCounter(u64 counter);
  void DeferedFree(Deko3DMemoryHeap& heap, Deko3DMemoryHeap::Allocation alloc);

  void UnbindPipeline(Deko3DPipeline* pipeline);
  void UnbindTexture(Deko3DTexture* tex);
  void UnbindTextureBuffer(Deko3DTextureBuffer* buf);
  void UnbindTextureSampler(Deko3DSampler* sampler);

  void SubmitCommandBuffer(bool wait, const char* reason, ...);
  void SubmitCommandBuffer(bool wait_for_completion);
  dk::CmdBuf GetCurrentCommandBuffer();
  dk::CmdBuf GetCurrentInitCommandBuffer();
  void AddCommandBufferMemory(dk::CmdBuf cmdbuf, size_t min_size);

  void CommitClear(dk::CmdBuf cmdbuf, Deko3DTexture* tex);
  void CommitRTClearInFB(Deko3DTexture* tex, u32 idx);

  std::string GetDriverInfo() const override;

  void FlushCommands() override;
  void WaitForGPUIdle() override;

  std::unique_ptr<GPUSwapChain> CreateSwapChain(const WindowInfo& wi, GPUVSyncMode vsync_mode,
                                                const ExclusiveFullscreenMode* exclusive_fullscreen_mode,
                                                std::optional<bool> exclusive_fullscreen_control,
                                                Error* error) override;
  std::unique_ptr<GPUTexture> CreateTexture(u32 width, u32 height, u32 layers, u32 levels, u32 samples,
                                            GPUTexture::Type type, GPUTextureFormat format, GPUTexture::Flags flags,
                                            const void* data = nullptr, u32 data_stride = 0,
                                            Error* error = nullptr) override;
  std::unique_ptr<GPUSampler> CreateSampler(const GPUSampler::Config& config, Error* error = nullptr) override;
  std::unique_ptr<GPUTextureBuffer> CreateTextureBuffer(GPUTextureBuffer::Format format, u32 size_in_elements,
                                                        Error* error = nullptr) override;

  std::unique_ptr<GPUDownloadTexture> CreateDownloadTexture(u32 width, u32 height, GPUTextureFormat format,
                                                            Error* error = nullptr) override;
  std::unique_ptr<GPUDownloadTexture> CreateDownloadTexture(u32 width, u32 height, GPUTextureFormat format,
                                                            void* memory, size_t memory_size, u32 memory_stride,
                                                            Error* error = nullptr) override;

  bool SupportsTextureFormat(GPUTextureFormat format) const override;
  void CopyTextureRegion(GPUTexture* dst, u32 dst_x, u32 dst_y, u32 dst_layer, u32 dst_level, GPUTexture* src,
                         u32 src_x, u32 src_y, u32 src_layer, u32 src_level, u32 width, u32 height) override;
  void ResolveTextureRegion(GPUTexture* dst, u32 dst_x, u32 dst_y, u32 dst_layer, u32 dst_level, GPUTexture* src,
                            u32 src_x, u32 src_y, u32 width, u32 height) override;
  void ClearRenderTarget(GPUTexture* t, u32 c) override;
  void ClearDepth(GPUTexture* t, float d) override;
  void InvalidateRenderTarget(GPUTexture* t) override;

  std::unique_ptr<GPUShader> CreateShaderFromBinary(GPUShaderStage stage, std::span<const u8> data,
                                                    Error* error) override;
  std::unique_ptr<GPUShader> CreateShaderFromSource(GPUShaderStage stage, GPUShaderLanguage language,
                                                    std::string_view source, const char* entry_point,
                                                    DynamicHeapArray<u8>* out_binary, Error* error) override;
  std::unique_ptr<GPUPipeline> LoadPipeline(const GPUPipeline::GraphicsConfig& config) override;
  std::unique_ptr<GPUPipeline> CreatePipeline(const GPUPipeline::GraphicsConfig& config, Error* error) override;
  std::unique_ptr<GPUPipeline> LoadPipeline(const GPUPipeline::ComputeConfig& config) override;
  std::unique_ptr<GPUPipeline> CreatePipeline(const GPUPipeline::ComputeConfig& config, Error* error) override;

#ifdef ENABLE_GPU_OBJECT_NAMES
  void PushDebugGroup(const char* name) override;
  void PopDebugGroup() override;
  void InsertDebugMessage(const char* msg) override;
#endif

  void MapVertexBuffer(u32 vertex_size, u32 vertex_count, void** map_ptr, u32* map_space,
                       u32* map_base_vertex) override;
  void UnmapVertexBuffer(u32 vertex_size, u32 vertex_count) override;
  void MapIndexBuffer(u32 index_count, DrawIndex** map_ptr, u32* map_space, u32* map_base_index) override;
  void UnmapIndexBuffer(u32 used_index_count) override;
  void* MapUniformBuffer(u32 size) override;
  void UnmapUniformBuffer(u32 size) override;
  void SetRenderTargets(GPUTexture* const* rts, u32 num_rts, GPUTexture* ds,
                        GPUPipeline::RenderPassFlag feedback_loop = GPUPipeline::NoRenderPassFlags) override;
  void SetPipeline(GPUPipeline* pipeline) override;
  void SetTextureSampler(u32 slot, GPUTexture* texture, GPUSampler* sampler) override;
  void SetTextureBuffer(GPUTextureBuffer* buffer) override;
  void SetViewport(const GSVector4i rc) override;
  void SetScissor(const GSVector4i rc) override;
  void Draw(u32 vertex_count, u32 base_vertex) override;
  void DrawWithPushConstants(u32 vertex_count, u32 base_vertex, const void* push_constants,
                             u32 push_constants_size) override;
  void DrawIndexed(u32 index_count, u32 base_index, u32 base_vertex) override;
  void DrawIndexedWithPushConstants(u32 index_count, u32 base_index, u32 base_vertex, const void* push_constants,
                                    u32 push_constants_size) override;
  void Dispatch(u32 threads_x, u32 threads_y, u32 threads_z, u32 group_size_x, u32 group_size_y,
                u32 group_size_z) override;

  GPUPresentResult BeginPresent(GPUSwapChain* swap_chain, u32 clear_color) override;
  void EndPresent(GPUSwapChain* swap_chain, bool explicit_present, u64 present_time) override;
  void SubmitPresent(GPUSwapChain* swap_chain) override;

  bool SetGPUTimingEnabled(bool enabled) override;
  float GetAndResetAccumulatedGPUTime() override;

protected:
  bool CreateDeviceAndMainSwapChain(std::string_view adapter, CreateFlags create_flags, const WindowInfo& wi,
                                    GPUVSyncMode vsync_mode, const ExclusiveFullscreenMode* exclusive_fullscreen_mode,
                                    std::optional<bool> exclusive_fullscreen_control, Error* error) override;
  void DestroyDevice() override;

  u16 GetShaderCacheVersion() const override;

private:
  static constexpr u32 TEXTURE_BUFFER_SLOT = 1;

  bool CreateBuffers();
  bool CreateCommandBuffers();

  s32 IsRenderTargetBound(const GPUTexture* tex) const;

  void MoveToNextCommandBuffer();
  void BeginCommandBuffer(u32 idx);
  void WaitForCommandBufferCompletion(u32 index);
  void SubmitCommandBuffer();
  void SubmitCommandBuffer(Deko3DSwapChain* present_swap_chain);

  void PushUniformBuffer(const void* data, u32 data_size);
  void PrepareTextures();
  void UpdateViewport();
  void UpdateScissor();
  void CreateNullTexture();

  void ApplyRasterizationState(GPUPipeline::RasterizationState rs);
  void ApplyDepthState(GPUPipeline::DepthState ds);
  void ApplyBlendState(GPUPipeline::BlendState bs);

  dk::Device m_device;
  bool m_owns_device = false;
  dk::Queue m_queue;

  Deko3DMemoryHeap m_general_heap;
  Deko3DMemoryHeap m_texture_heap;
  Deko3DMemoryHeap m_shader_heap;

  std::unique_ptr<Deko3DStreamBuffer> m_vertex_buffer;
  std::unique_ptr<Deko3DStreamBuffer> m_index_buffer;
  std::unique_ptr<Deko3DStreamBuffer> m_uniform_buffer;
  std::unique_ptr<Deko3DStreamBuffer> m_texture_upload_buffer;

  Deko3DMemoryHeap::Allocation m_push_buffer = {};

  struct CommandBuffer
  {
    std::array<dk::UniqueCmdBuf, COMMAND_BUFFER_TYPES> command_buffers;
    std::array<std::vector<Deko3DMemoryHeap::Allocation>, COMMAND_BUFFER_TYPES> command_memory;
    Deko3DMemoryHeap::Allocation image_descriptors;
    Deko3DMemoryHeap::Allocation sampler_descriptors;
    u32 next_image_descriptor = 0;
    u32 next_sampler_descriptor = 0;
    dk::Fence fence;
    dk::Fence release_fence;
    bool release_fence_valid = false;
    u64 fence_counter = 0;
    bool init_buffer_used = false;
  };
  std::array<CommandBuffer, NUM_COMMAND_BUFFERS> m_frame_resources;
  std::deque<std::tuple<u64, std::reference_wrapper<Deko3DMemoryHeap>, Deko3DMemoryHeap::Allocation>> m_cleanup_objects;

  u32 m_current_frame = 0;
  u64 m_next_fence_counter = 1;
  u64 m_completed_fence_counter = 0;
  u64 m_barrier_counter = 0;

  std::unique_ptr<Deko3DTexture> m_null_texture;

  GSVector4i m_last_viewport = {};
  GSVector4i m_last_scissor = GSVector4i::cxpr(0, 0, 1, 1);

  Deko3DPipeline* m_current_pipeline = nullptr;
  GPUPipeline::BlendState m_last_blend_state = {};
  GPUPipeline::DepthState m_last_depth_state = {};
  GPUPipeline::RasterizationState m_last_rasterization_state = {};
  std::array<Deko3DTexture*, MAX_TEXTURE_SAMPLERS> m_current_textures = {};
  std::array<Deko3DSampler*, MAX_TEXTURE_SAMPLERS> m_current_samplers = {};
  Deko3DTextureBuffer* m_current_texture_buffer = nullptr;
  std::array<Deko3DTexture*, MAX_RENDER_TARGETS> m_current_render_targets = {};
  Deko3DTexture* m_current_depth_target = nullptr;
  u32 m_num_current_render_targets = 0;
  u32 m_textures_dirty = 0;
};

class Deko3DSwapChain final : public GPUSwapChain
{
public:
  static constexpr size_t NUM_SWAPCHAIN_IMAGES = 2;

  ~Deko3DSwapChain() override;

  static std::unique_ptr<Deko3DSwapChain> Create(const WindowInfo& wi, GPUVSyncMode vsync_mode, Error* error);

  ALWAYS_INLINE Deko3DTexture* GetCurrentImage() { return m_images[m_current_slot].get(); }

  bool ResizeBuffers(u32 new_width, u32 new_height, Error* error) override;
  bool SetVSyncMode(GPUVSyncMode mode, Error* error) override;

  void AcquireNextImage();
  void PresentImage();
  void ReleaseImage();

private:
  Deko3DSwapChain(const WindowInfo& wi, GPUVSyncMode vsync_mode, dk::Swapchain swapchain,
                  std::array<std::unique_ptr<Deko3DTexture>, NUM_SWAPCHAIN_IMAGES>& images);

  dk::Swapchain m_swapchain;
  int m_current_slot = 0;

  std::array<std::unique_ptr<Deko3DTexture>, NUM_SWAPCHAIN_IMAGES> m_images;
};

PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_memory_heap.cpp
cat > 'src/util/deko3d_memory_heap.cpp' <<'PATCHEND'
// Copyright 2016 Dolphin Emulator Project
// Copyright 2020 DuckStation Emulator Project
// Licensed under GPLv2+
// Refer to the LICENSE file included

#include "deko3d_memory_heap.h"
#include "deko3d_device.h"

#include "common/align.h"
#include "common/assert.h"

#include <cstdio>
#include <cstring>

void Deko3DMemoryHeap::BlockListPushFront(Block*& head, Block* block)
{
  if (head)
  {
    DebugAssert(head->prev == nullptr);
    head->prev = block;
  }

  block->prev = nullptr;
  block->next = head;
  head = block;
}

Deko3DMemoryHeap::Block* Deko3DMemoryHeap::BlockListPopFront(Block*& head)
{
  Block* result = head;
  DebugAssertMsg(result, "popping from empty block list");

  head = result->next;
  if (head)
    head->prev = nullptr;

  return result;
}

void Deko3DMemoryHeap::BlockListRemove(Block*& head, Block* block)
{
  DebugAssert((head == block) == !block->prev);
  if (!block->prev)
    head = block->next;

  if (block->prev)
    block->prev->next = block->next;
  if (block->next)
    block->next->prev = block->prev;
}

void Deko3DMemoryHeap::MapSizeToSecondLevel(uint32_t size, uint32_t& fl, uint32_t& sl)
{
  DebugAssertMsg(size >= 32, "block smaller than 32 bytes? Maybe freeing uninitialized block?");
  fl = 31 - __builtin_clz(size);
  sl = (size - (1 << fl)) >> (fl - 5);
}

void Deko3DMemoryHeap::MarkFree(Block* block)
{
  DebugAssert(!block->free);
  block->free = true;
  uint32_t fl, sl;
  MapSizeToSecondLevel(block->size, fl, sl);

  BlockListPushFront(m_second_free_list[(fl - 5) * 32 + sl], block);

  m_first_free_list |= 1 << (fl - 5);
  m_second_free_list_bits[fl - 5] |= 1 << sl;
}

void Deko3DMemoryHeap::UnmarkFree(Block* block)
{
  DebugAssert(block->free);
  block->free = false;
  uint32_t fl, sl;
  MapSizeToSecondLevel(block->size, fl, sl);

  BlockListRemove(m_second_free_list[(fl - 5) * 32 + sl], block);

  if (!m_second_free_list[(fl - 5) * 32 + sl])
  {
    m_second_free_list_bits[fl - 5] &= ~(1 << sl);

    if (m_second_free_list_bits[fl - 5] == 0)
      m_first_free_list &= ~(1 << (fl - 5));
  }
}

Deko3DMemoryHeap::Block* Deko3DMemoryHeap::SplitBlockRight(Block* block, uint32_t offset)
{
  DebugAssert(!block->free);
  DebugAssert(offset < block->size);
  Block* newBlock = BlockListPopFront(m_block_pool_unused);

  newBlock->offset = block->offset + offset;
  newBlock->size = block->size - offset;
  newBlock->sibling_left = block;
  newBlock->sibling_right = block->sibling_right;
  newBlock->free = false;
  if (newBlock->sibling_right)
  {
    DebugAssert(newBlock->sibling_right->sibling_left == block);
    newBlock->sibling_right->sibling_left = newBlock;
  }

  block->size -= newBlock->size;
  block->sibling_right = newBlock;

  return newBlock;
}

Deko3DMemoryHeap::Block* Deko3DMemoryHeap::MergeBlocksLeft(Block* block, Block* other)
{
  DebugAssert(block->sibling_right == other);
  DebugAssert(other->sibling_left == block);
  DebugAssert(!block->free);
  DebugAssert(!other->free);
  DebugAssert(block->offset + block->size == other->offset);
  block->size += other->size;
  block->sibling_right = other->sibling_right;
  if (block->sibling_right)
  {
    DebugAssert(block->sibling_right->sibling_left == other);
    block->sibling_right->sibling_left = block;
  }

  BlockListPushFront(m_block_pool_unused, other);

  return block;
}

Deko3DMemoryHeap::Deko3DMemoryHeap() = default;

Deko3DMemoryHeap::~Deko3DMemoryHeap()
{
  Destroy();
}

bool Deko3DMemoryHeap::Create(uint32_t size, uint32_t flags, uint32_t blockPoolSize)
{
  DebugAssert((size & (DK_MEMBLOCK_ALIGNMENT - 1)) == 0 && "block size not properly aligned");
  uint32_t sizeLog2 = 31 - __builtin_clz(size);
  if (((uint32_t)1 << sizeLog2) > size)
    sizeLog2++; // round up to the next power of two
  DebugAssert(sizeLog2 >= 5);

  m_memblock = dk::MemBlockMaker{Deko3DDevice::GetInstance().GetDkDevice(), size}
                 .setFlags(flags)
                 .create();

  if (!m_memblock)
    return false;

  uint32_t rows = sizeLog2 - 4; // remove rows below 32 bytes and round up to next

  m_second_free_list_bits = new uint32_t[rows];
  memset(m_second_free_list_bits, 0, rows * 4);
  m_second_free_list = new Block*[rows * 32];
  memset(m_second_free_list, 0, rows * 32 * 8);

  m_block_pool = new Block[blockPoolSize];
  memset(m_block_pool, 0, sizeof(Block) * blockPoolSize);
  for (uint32_t i = 0; i < blockPoolSize; i++)
    BlockListPushFront(m_block_pool_unused, &m_block_pool[i]);

  Block* heap = BlockListPopFront(m_block_pool_unused);
  heap->offset = 0;
  heap->size = size - (flags & DkMemBlockFlags_Code ? DK_SHADER_CODE_UNUSABLE_SIZE : 0);
  heap->sibling_left = nullptr;
  heap->sibling_right = nullptr;
  heap->free = false;
  MarkFree(heap);

  return true;
}

void Deko3DMemoryHeap::Destroy()
{
  if (IsValid())
  {
    m_memblock.destroy();
    m_memblock = {};

    delete[] m_block_pool;
    delete[] m_second_free_list;
    delete[] m_second_free_list_bits;
  }
}

Deko3DMemoryHeap::Allocation Deko3DMemoryHeap::Alloc(uint32_t size, uint32_t align)
{
  DebugAssert(IsValid());
  DebugAssert(size > 0);
  DebugAssertMsg((align & (align - 1)) == 0, "alignment must be a power of two");
  align = std::max((uint32_t)32, align);
  size = Common::AlignUp(size, align);


  uint32_t fl, sl;
  MapSizeToSecondLevel(size + (align > 32 ? align : 0), fl, sl);

  uint32_t secondFreeListBits = m_second_free_list_bits[fl - 5] & (0xFFFFFFFF << (sl + 1));

  if (sl == 31 || secondFreeListBits == 0)
  {
    uint32_t firstFreeListBits = m_first_free_list & (0xFFFFFFFF << (fl - 5 + 1));
    DebugAssertMsg(firstFreeListBits, "out of memory :(");

    fl = __builtin_ctz(firstFreeListBits) + 5;
    secondFreeListBits = m_second_free_list_bits[fl - 5];
    DebugAssert(secondFreeListBits);
    sl = __builtin_ctz(secondFreeListBits);
  }
  DebugAssertMsg(secondFreeListBits, "out of memory :(");

  sl = __builtin_ctz(secondFreeListBits);

  Block* block = m_second_free_list[(fl - 5) * 32 + sl];
  UnmarkFree(block);

  if ((block->offset & (align - 1)) > 0)
  {
    DebugAssert(align > 32);
    Block* newBlock = SplitBlockRight(block, ((block->offset + align - 1) & ~(align - 1)) - block->offset);
    MarkFree(block);
    block = newBlock;
  }
  if (block->size > size)
  {
    MarkFree(SplitBlockRight(block, size));
  }

  DebugAssert((block->offset & (align - 1)) == 0);
  DebugAssert(block->size == size);
  return {static_cast<uint32_t>(block - m_block_pool), block->offset, block->size};
}

void Deko3DMemoryHeap::Free(Allocation allocation)
{
  DebugAssert(IsValid());
  Block* block = &m_block_pool[allocation.blockIdx];
  DebugAssert(!block->free);

  if (block->sibling_left && block->sibling_left->free)
  {
    UnmarkFree(block->sibling_left);
    block = MergeBlocksLeft(block->sibling_left, block);
  }
  if (block->sibling_right && block->sibling_right->free)
  {
    UnmarkFree(block->sibling_right);
    block = MergeBlocksLeft(block, block->sibling_right);
  }

  MarkFree(block);
}
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_memory_heap.h
cat > 'src/util/deko3d_memory_heap.h' <<'PATCHEND'
// Copyright 2016 Dolphin Emulator Project
// Copyright 2020 DuckStation Emulator Project
// Licensed under GPLv2+
// Refer to the LICENSE file included.
#pragma once

#include "common/types.h"

#include <stdint.h>

#include <deko3d.hpp>

class Deko3DMemoryHeap
{
public:
  Deko3DMemoryHeap();
  ~Deko3DMemoryHeap();

  bool Create(u32 size, u32 flags, u32 block_pool_size);
  void Destroy();

  dk::MemBlock GetMemBlock() { return m_memblock; }

  ALWAYS_INLINE bool IsValid() { return m_memblock; }

  struct Allocation
  {
    u32 blockIdx = 0;
    u32 offset = 0, size = 0;
  };

  Allocation Alloc(u32 size, u32 align);
  void Free(Allocation allocation);

  DkGpuAddr GPUPointer(const Allocation& allocation) { return m_memblock.getGpuAddr() + allocation.offset; }

  template<typename T>
  ALWAYS_INLINE T* CPUPointer(const Allocation& allocation)
  {
    return reinterpret_cast<T*>(static_cast<uint8_t*>(m_memblock.getCpuAddr()) + allocation.offset);
  }

private:
  struct Block
  {
    bool free;
    u32 offset, size;
    Block *sibling_left, *sibling_right;
    Block *next, *prev;
  };


  u32 m_first_free_list = 0;
  u32* m_second_free_list_bits;
  Block** m_second_free_list;

  Block* m_block_pool;
  Block* m_block_pool_unused = nullptr;

  u32 m_used = 0;

  void BlockListPushFront(Block*& head, Block* block);
  Block* BlockListPopFront(Block*& head);
  void BlockListRemove(Block*& head, Block* block);
  void MapSizeToSecondLevel(u32 size, u32& fl, u32& sl);
  void MarkFree(Block* block);
  void UnmarkFree(Block* block);
  Block* SplitBlockRight(Block* block, u32 offset);
  Block* MergeBlocksLeft(Block* block, Block* other);

  dk::MemBlock m_memblock;
};
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_pipeline.cpp
cat > 'src/util/deko3d_pipeline.cpp' <<'PATCHEND'
#include "deko3d_pipeline.h"

#include "common/assert.h"
#include "common/error.h"
#include "common/log.h"

#include <array>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <span>
#include <string>

#include <uam.h>

#ifdef __SWITCH__
#include <switch.h>
#endif

#include "deko3d_device.h"

LOG_CHANNEL(GPUDevice);

static constexpr bool UAM_DEBUG_VERBOSE = false;
static void uam_emit(const char* buf)
{
  if constexpr (!UAM_DEBUG_VERBOSE)
    return;
  INFO_LOG("UAM: {}", buf);
#ifdef __SWITCH__
  char line[320];
  int n = std::snprintf(line, sizeof(line), "UAM: %s\n", buf);
  if (n > 0)
    svcOutputDebugString(line, (n < (int)sizeof(line)) ? n : (int)sizeof(line) - 1);
#endif
}
extern "C" {
void uam_debug_log(const char* msg)
{
  if constexpr (!UAM_DEBUG_VERBOSE) return;
  uam_emit(msg);
}
void uam_debug_printf(const char* fmt, ...)
{
  if constexpr (!UAM_DEBUG_VERBOSE) return;
  char buf[256];
  std::va_list ap;
  va_start(ap, fmt);
  std::vsnprintf(buf, sizeof(buf), fmt, ap);
  va_end(ap);
  uam_emit(buf);
}
void __uam_uam_debug_log(const char* msg)
{
  if constexpr (!UAM_DEBUG_VERBOSE) return;
  uam_emit(msg);
}
void __uam_uam_debug_printf(const char* f, ...)
{
  if constexpr (!UAM_DEBUG_VERBOSE) return;
  char buf[256]; std::va_list ap; va_start(ap, f);
  std::vsnprintf(buf, sizeof(buf), f, ap); va_end(ap);
  uam_emit(buf);
}
}

Deko3DInternalShader::Deko3DInternalShader(const dk::Shader& shader, Deko3DMemoryHeap::Allocation memory)
  : shader(shader), memory(memory)
{
}

Deko3DInternalShader::~Deko3DInternalShader()
{
  DebugAssert(shader.isValid());
  Deko3DDevice::GetInstance().DeferedFree(Deko3DDevice::GetInstance().GetShaderHeap(), memory);
}

Deko3DShader::Deko3DShader(GPUShaderStage stage, dk::Shader shader, Deko3DMemoryHeap::Allocation memory)
  : GPUShader(stage), m_internal_shader(std::make_shared<Deko3DInternalShader>(shader, memory))
{
}

struct DkshHeader
{
  uint32_t magic;     // DKSH_MAGIC
  uint32_t header_sz; // sizeof(DkshHeader)
  uint32_t control_sz;
  uint32_t code_sz;
  uint32_t programs_off;
  uint32_t num_programs;
};

std::unique_ptr<GPUShader> Deko3DDevice::CreateShaderFromBinary(GPUShaderStage stage, std::span<const u8> data,
                                                                Error* error)
{
  Deko3DMemoryHeap& shader_heap = GetShaderHeap();
  auto memory = shader_heap.Alloc(static_cast<u32>(data.size_bytes()), DK_SHADER_CODE_ALIGNMENT);
  std::memcpy(shader_heap.CPUPointer<void>(memory), data.data(), data.size_bytes());

  dk::Shader shader;
  dk::ShaderMaker{shader_heap.GetMemBlock(), memory.offset}.initialize(shader);

  return std::unique_ptr<Deko3DShader>(new Deko3DShader(stage, shader, memory));
}

std::unique_ptr<GPUShader> Deko3DDevice::CreateShaderFromSource(GPUShaderStage stage, GPUShaderLanguage language,
                                                                std::string_view source, const char* entry_point,
                                                                DynamicHeapArray<u8>* out_binary, Error* error)
{
  if (stage >= GPUShaderStage::MaxCount)
  {
    Error::SetStringFmt(error, "Unknown shader stage {}", static_cast<u32>(stage));
    return {};
  }
  if (std::strcmp(entry_point, "main") != 0)
  {
    Error::SetStringFmt(error, "Entry point must be 'main', got '{}'", entry_point);
    return {};
  }

  static constexpr uam_pipeline_stage to_uam_stage[] = {
    uam_pipeline_stage_vertex, uam_pipeline_stage_fragment,
    uam_pipeline_stage_geometry, uam_pipeline_stage_compute};

  std::string source_nt(source);

  u8* shader_out = nullptr;
  u32 shader_size = 0;
  INFO_LOG("UAM: calling uam_compileDksh ({} stage, {} bytes)...",
           static_cast<u32>(stage) < 4 ? "vfgc"[static_cast<u32>(stage)] : '?', source_nt.size());
  const bool ok = uam_compileDksh(to_uam_stage[static_cast<u32>(stage)], source_nt.c_str(), 3, &shader_out, &shader_size);
  INFO_LOG("UAM: uam_compileDksh returned ok={} size={}", ok, shader_size);
  if (!ok)
  {
    static constexpr const char* stage_str[] = {"vertex", "fragment", "geometry", "compute"};
    ERROR_LOG("Failed to compile {} shader ({} bytes):\n{}",
              stage_str[static_cast<u32>(stage)], source_nt.size(), source_nt);
    Error::SetStringView(error, "uam_compileDksh failed");
    return {};
  }

  INFO_LOG("UAM: creating shader from binary ({} bytes)...", shader_size);
  std::span<const u8> bin{static_cast<const u8*>(shader_out), static_cast<size_t>(shader_size)};
  auto result = CreateShaderFromBinary(stage, bin, error);
  INFO_LOG("UAM: CreateShaderFromBinary {}", result ? "OK" : "FAILED");

  if (out_binary)
  {
    out_binary->resize(shader_size);
    std::memcpy(out_binary->data(), shader_out, shader_size);
  }

  std::free(shader_out);
  return result;
}

Deko3DPipeline::~Deko3DPipeline()
{
  Deko3DDevice::GetInstance().UnbindPipeline(this);
}

void Deko3DPipeline::SetDebugName(std::string_view name)
{
}

Deko3DPipeline::Deko3DPipeline(Layout layout, const RasterizationState& rs, const DepthState& ds, const BlendState& bs,
                               DkPrimitive topology, u32 num_attribs,
                               const std::array<DkVtxAttribState, VertexAttribute::MaxAttributes>& attribs, u32 stride,
                               std::shared_ptr<Deko3DInternalShader> vtx_shader,
                               std::shared_ptr<Deko3DInternalShader> frg_shader,
                               std::shared_ptr<Deko3DInternalShader> geom_shader)
  : m_layout(layout), m_blend_state(bs), m_rasterization_state(rs), m_depth_state(ds), m_topology(topology),
    m_vertex_shader(vtx_shader), m_fragment_shader(frg_shader), m_geometry_shader(geom_shader), m_attributes(attribs),
    m_num_attributes(static_cast<u8>(num_attribs)), m_stride(static_cast<u8>(stride))
{
}

std::unique_ptr<GPUPipeline> Deko3DDevice::CreatePipeline(const GPUPipeline::GraphicsConfig& config, Error* error)
{
  static constexpr std::array<DkPrimitive, static_cast<u32>(GPUPipeline::Primitive::MaxCount)> primitives = {{
    DkPrimitive_Points,
    DkPrimitive_Lines,
    DkPrimitive_Triangles,
    DkPrimitive_TriangleStrip,
  }};

  std::shared_ptr<Deko3DInternalShader> vtx_shader =
    static_cast<Deko3DShader*>(config.vertex_shader)->GetInternalShader();
  std::shared_ptr<Deko3DInternalShader> frg_shader =
    static_cast<Deko3DShader*>(config.fragment_shader)->GetInternalShader();
  std::shared_ptr<Deko3DInternalShader> geom_shader =
    config.geometry_shader ? static_cast<Deko3DShader*>(config.geometry_shader)->GetInternalShader() : nullptr;

  struct VAMapping
  {
    DkVtxAttribType type;
    std::array<DkVtxAttribSize, 4> sizes;
  };
  static constexpr std::array<VAMapping, static_cast<u8>(GPUPipeline::VertexAttribute::Type::MaxCount)>
    format_mapping = {{
      {DkVtxAttribType_Float, {DkVtxAttribSize_1x32, DkVtxAttribSize_2x32, DkVtxAttribSize_3x32, DkVtxAttribSize_4x32}},
      {DkVtxAttribType_Uint,  {DkVtxAttribSize_1x8,  DkVtxAttribSize_2x8,  DkVtxAttribSize_3x8,  DkVtxAttribSize_4x8}},
      {DkVtxAttribType_Sint,  {DkVtxAttribSize_1x8,  DkVtxAttribSize_2x8,  DkVtxAttribSize_3x8,  DkVtxAttribSize_4x8}},
      {DkVtxAttribType_Unorm, {DkVtxAttribSize_1x8,  DkVtxAttribSize_2x8,  DkVtxAttribSize_3x8,  DkVtxAttribSize_4x8}},
      {DkVtxAttribType_Uint,  {DkVtxAttribSize_1x16, DkVtxAttribSize_2x16, DkVtxAttribSize_3x16, DkVtxAttribSize_4x16}},
      {DkVtxAttribType_Sint,  {DkVtxAttribSize_1x16, DkVtxAttribSize_2x16, DkVtxAttribSize_3x16, DkVtxAttribSize_4x16}},
      {DkVtxAttribType_Unorm, {DkVtxAttribSize_1x16, DkVtxAttribSize_2x16, DkVtxAttribSize_3x16, DkVtxAttribSize_4x16}},
      {DkVtxAttribType_Uint,  {DkVtxAttribSize_1x32, DkVtxAttribSize_2x32, DkVtxAttribSize_3x32, DkVtxAttribSize_4x32}},
      {DkVtxAttribType_Sint,  {DkVtxAttribSize_1x32, DkVtxAttribSize_2x32, DkVtxAttribSize_3x32, DkVtxAttribSize_4x32}},
    }};

  std::array<DkVtxAttribState, GPUPipeline::VertexAttribute::MaxAttributes> attributes{};
  for (size_t i = 0; i < config.input_layout.vertex_attributes.size(); i++)
  {
    const GPUPipeline::VertexAttribute& va = config.input_layout.vertex_attributes[i];
    const VAMapping& m = format_mapping[static_cast<u8>(va.type.GetValue())];
    attributes[i] = DkVtxAttribState{0, 0, va.offset, m.sizes[va.components.GetValue() - 1], m.type, 0};
  }

  auto p = std::unique_ptr<GPUPipeline>(
    new Deko3DPipeline(config.layout, config.rasterization, config.depth, config.blend,
                       primitives[static_cast<u32>(config.primitive)],
                       static_cast<u32>(config.input_layout.vertex_attributes.size()), attributes,
                       config.input_layout.vertex_stride, vtx_shader, frg_shader, geom_shader));
  return p;
}

std::unique_ptr<GPUPipeline> Deko3DDevice::LoadPipeline(const GPUPipeline::GraphicsConfig& config)
{
  return CreatePipeline(config, nullptr);
}

std::unique_ptr<GPUPipeline> Deko3DDevice::LoadPipeline(const GPUPipeline::ComputeConfig& config)
{
  return {};
}

std::unique_ptr<GPUPipeline> Deko3DDevice::CreatePipeline(const GPUPipeline::ComputeConfig& config, Error* error)
{
  Error::SetStringView(error, "Compute pipelines not supported on deko3d backend");
  return nullptr;
}

void Deko3DDevice::ApplyRasterizationState(GPUPipeline::RasterizationState rs)
{
  if (m_last_rasterization_state == rs)
    return;

  static constexpr std::array<DkFace, static_cast<u32>(GPUPipeline::CullMode::MaxCount)> map_cull_face{
    {DkFace_None, DkFace_Front, DkFace_Back}};

  dk::RasterizerState d3d_state;
  d3d_state.setCullMode(map_cull_face[static_cast<u32>(rs.cull_mode.GetValue())]);

  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();
  cmdbuf.bindRasterizerState(d3d_state);

  m_last_rasterization_state = rs;
}

void Deko3DDevice::ApplyDepthState(GPUPipeline::DepthState ds)
{
  if (m_last_depth_state == ds)
    return;

  static constexpr std::array<DkCompareOp, static_cast<u32>(GPUPipeline::DepthFunc::MaxCount)> map_func{
    {DkCompareOp_Never, DkCompareOp_Always, DkCompareOp_Less, DkCompareOp_Lequal, DkCompareOp_Greater,
     DkCompareOp_Gequal, DkCompareOp_Equal}};

  dk::DepthStencilState d3d_state;
  d3d_state.setDepthTestEnable(ds.depth_test != GPUPipeline::DepthFunc::Always || ds.depth_write)
    .setDepthCompareOp(map_func[static_cast<u32>(ds.depth_test.GetValue())])
    .setDepthWriteEnable(ds.depth_write);

  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();
  cmdbuf.bindDepthStencilState(d3d_state);

  m_last_depth_state = ds;
}

void Deko3DDevice::ApplyBlendState(GPUPipeline::BlendState bs)
{
  static constexpr std::array<DkBlendFactor, static_cast<u32>(GPUPipeline::BlendFunc::MaxCount)> blend_mapping = {{
    DkBlendFactor_Zero,
    DkBlendFactor_One,
    DkBlendFactor_SrcColor,
    DkBlendFactor_InvSrcColor,
    DkBlendFactor_DstColor,
    DkBlendFactor_InvDstColor,
    DkBlendFactor_SrcAlpha,
    DkBlendFactor_InvSrcAlpha,
    DkBlendFactor_Src1Alpha,
    DkBlendFactor_InvSrc1Alpha,
    DkBlendFactor_DstAlpha,
    DkBlendFactor_InvDstAlpha,
    DkBlendFactor_ConstColor,
    DkBlendFactor_InvConstColor,
  }};

  static constexpr std::array<DkBlendOp, static_cast<u32>(GPUPipeline::BlendOp::MaxCount)> op_mapping = {{
    DkBlendOp_Add, DkBlendOp_Sub, DkBlendOp_RevSub, DkBlendOp_Min, DkBlendOp_Max,
  }};

  if (bs == m_last_blend_state)
    return;

  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();

  if (bs.enable != m_last_blend_state.enable)
  {
    dk::ColorState dk_colorstate;
    dk_colorstate.setBlendEnable(0, bs.enable);
    cmdbuf.bindColorState(dk_colorstate);
  }

  if (bs.enable)
  {
    if (bs.blend_factors != m_last_blend_state.blend_factors || bs.blend_ops != m_last_blend_state.blend_ops)
    {
      dk::BlendState dk_blendstate;
      dk_blendstate
        .setFactors(blend_mapping[static_cast<u8>(bs.src_blend.GetValue())],
                    blend_mapping[static_cast<u8>(bs.dst_blend.GetValue())],
                    blend_mapping[static_cast<u8>(bs.src_alpha_blend.GetValue())],
                    blend_mapping[static_cast<u8>(bs.dst_alpha_blend.GetValue())])
        .setOps(op_mapping[static_cast<u8>(bs.blend_op.GetValue())],
                op_mapping[static_cast<u8>(bs.alpha_blend_op.GetValue())]);
      cmdbuf.bindBlendStates(0, {dk_blendstate});
    }

    if (bs.constant != m_last_blend_state.constant)
      cmdbuf.setBlendConst(bs.GetConstantRed(), bs.GetConstantGreen(), bs.GetConstantBlue(), bs.GetConstantAlpha());
  }
  else
  {
    bs.blend_factors.SetValue(m_last_blend_state.blend_factors);
    bs.blend_ops.SetValue(m_last_blend_state.blend_ops);
    bs.constant.SetValue(m_last_blend_state.constant);
  }

  if (bs.write_mask != m_last_blend_state.write_mask)
  {
    dk::ColorWriteState dk_colorwritestate;
    dk_colorwritestate.setMask(0, bs.write_mask.GetValue());
    cmdbuf.bindColorWriteState(dk_colorwritestate);
  }

  m_last_blend_state = bs;
}

void Deko3DDevice::SetPipeline(GPUPipeline* pipeline)
{
  if (pipeline == m_current_pipeline)
    return;

  Deko3DPipeline* const P = static_cast<Deko3DPipeline*>(pipeline);

  m_textures_dirty |= 1u | (1u << TEXTURE_BUFFER_SLOT);

  ApplyRasterizationState(P->GetRasterizationState());
  ApplyDepthState(P->GetDepthState());
  ApplyBlendState(P->GetBlendState());

  dk::CmdBuf cmdbuf = GetCurrentCommandBuffer();
  cmdbuf.bindVtxAttribState(dk::detail::ArrayProxy<const DkVtxAttribState>(P->m_num_attributes, &P->m_attributes[0]));
  cmdbuf.bindVtxBufferState({{P->m_stride, 0}});

  if (P->m_geometry_shader)
    cmdbuf.bindShaders(DkStageFlag_GraphicsMask,
                       {&P->m_vertex_shader->shader, &P->m_geometry_shader->shader, &P->m_fragment_shader->shader});
  else
    cmdbuf.bindShaders(DkStageFlag_GraphicsMask, {&P->m_vertex_shader->shader, &P->m_fragment_shader->shader});

  m_current_pipeline = P;
}
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_pipeline.h
cat > 'src/util/deko3d_pipeline.h' <<'PATCHEND'
// SPDX-FileCopyrightText: 2019-2023 Connor McLaughlin <stenzek@gmail.com>
// SPDX-License-Identifier: (GPL-3.0 OR CC-BY-NC-ND-4.0)

#pragma once

#include "gpu_device.h"

#include "deko3d_memory_heap.h"

#include <memory>

#include <deko3d.hpp>

class Deko3DDevice;

struct Deko3DInternalShader
{
  Deko3DInternalShader(const dk::Shader& shader, Deko3DMemoryHeap::Allocation memory);
  ~Deko3DInternalShader();

  dk::Shader shader;
  Deko3DMemoryHeap::Allocation memory;
};

class Deko3DShader final : public GPUShader
{
  friend Deko3DDevice;

public:
  ALWAYS_INLINE std::shared_ptr<Deko3DInternalShader> GetInternalShader() { return m_internal_shader; }

  void SetDebugName(std::string_view name)
  { /* not really implementable */
  }

private:
  Deko3DShader(GPUShaderStage stage, dk::Shader shader, Deko3DMemoryHeap::Allocation memory);

  std::shared_ptr<Deko3DInternalShader> m_internal_shader;
};

class Deko3DPipeline final : public GPUPipeline
{
  friend Deko3DDevice;

public:
  ~Deko3DPipeline() override;

  void SetDebugName(std::string_view name);

  ALWAYS_INLINE const RasterizationState& GetRasterizationState() const { return m_rasterization_state; }
  ALWAYS_INLINE const DepthState& GetDepthState() const { return m_depth_state; }
  ALWAYS_INLINE const BlendState& GetBlendState() const { return m_blend_state; }

  DkPrimitive GetTopology() const { return m_topology; }
  Layout GetLayout() const { return m_layout; }

private:
  Deko3DPipeline(Layout layout, const RasterizationState& rs, const DepthState& ds, const BlendState& bs,
                 DkPrimitive topology, u32 num_attribs,
                 const std::array<DkVtxAttribState, VertexAttribute::MaxAttributes>& attribs, u32 stride,
                 std::shared_ptr<Deko3DInternalShader> vtx_shader, std::shared_ptr<Deko3DInternalShader> frg_shader,
                 std::shared_ptr<Deko3DInternalShader> geom_shader);

  Layout m_layout;
  BlendState m_blend_state;
  RasterizationState m_rasterization_state;
  DepthState m_depth_state;
  DkPrimitive m_topology;

  std::shared_ptr<Deko3DInternalShader> m_vertex_shader, m_fragment_shader, m_geometry_shader;

  std::array<DkVtxAttribState, VertexAttribute::MaxAttributes> m_attributes;
  u8 m_num_attributes, m_stride;
};
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_stream_buffer.cpp
cat > 'src/util/deko3d_stream_buffer.cpp' <<'PATCHEND'
#include "deko3d_stream_buffer.h"

#include "deko3d_device.h"

#include "common/align.h"
#include "common/assert.h"
#include "common/log.h"

Deko3DStreamBuffer::Deko3DStreamBuffer(Deko3DMemoryHeap::Allocation buffer)
{
  m_current_offset = 0;
  m_current_gpu_position = 0;
  m_tracked_fences.clear();
  m_buffer = buffer;
  m_host_pointer = Deko3DDevice::GetInstance().GetGeneralHeap().CPUPointer<u8>(buffer);
  m_pointer = Deko3DDevice::GetInstance().GetGeneralHeap().GPUPointer(buffer);
}

Deko3DStreamBuffer::~Deko3DStreamBuffer()
{
  Deko3DDevice& device = Deko3DDevice::GetInstance();
  device.DeferedFree(device.GetGeneralHeap(), m_buffer);
}

std::unique_ptr<Deko3DStreamBuffer> Deko3DStreamBuffer::Create(u32 size)
{
  Deko3DMemoryHeap::Allocation buffer = Deko3DDevice::GetInstance().GetGeneralHeap().Alloc(size, 256);

  return std::unique_ptr<Deko3DStreamBuffer>(new Deko3DStreamBuffer(buffer));
}

bool Deko3DStreamBuffer::ReserveMemory(u32 num_bytes, u32 alignment)
{
  const u32 required_bytes = num_bytes + alignment;

  if (required_bytes > GetCurrentSize())
  {
    Panic("Stream buffer overflow");
    return false;
  }

  UpdateGPUPosition();

  if (m_current_offset >= m_current_gpu_position)
  {
    const u32 remaining_bytes = GetCurrentSize() - m_current_offset;
    if (required_bytes <= remaining_bytes)
    {
      m_current_offset = Common::AlignUp(m_current_offset, alignment);
      m_current_space = GetCurrentSize() - m_current_offset;
      return true;
    }

    if (required_bytes < m_current_gpu_position)
    {
      m_current_offset = 0;
      m_current_space = m_current_gpu_position - 1;
      return true;
    }
  }

  if (m_current_offset < m_current_gpu_position)
  {
    const u32 remaining_bytes = m_current_gpu_position - m_current_offset;
    if (required_bytes < remaining_bytes)
    {
      m_current_offset = Common::AlignUp(m_current_offset, alignment);
      m_current_space = m_current_gpu_position - m_current_offset - 1;
      return true;
    }
  }

  if (WaitForClearSpace(required_bytes))
  {
    const u32 align_diff = Common::AlignUp(m_current_offset, alignment) - m_current_offset;
    m_current_offset += align_diff;
    m_current_space -= align_diff;
    return true;
  }

  return false;
}

void Deko3DStreamBuffer::CommitMemory(u32 final_num_bytes)
{
  DebugAssert((m_current_offset + final_num_bytes) <= m_buffer.size);
  DebugAssert(final_num_bytes <= m_current_space);

  m_current_offset += final_num_bytes;
  m_current_space -= final_num_bytes;
  UpdateCurrentFencePosition();
}

void Deko3DStreamBuffer::UpdateCurrentFencePosition()
{
  const u64 counter = Deko3DDevice::GetInstance().GetCurrentFenceCounter();
  if (!m_tracked_fences.empty() && m_tracked_fences.back().first == counter)
  {
    m_tracked_fences.back().second = m_current_offset;
    return;
  }

  m_tracked_fences.emplace_back(counter, m_current_offset);
}

void Deko3DStreamBuffer::UpdateGPUPosition()
{
  auto start = m_tracked_fences.begin();
  auto end = start;

  const u64 completed_counter = Deko3DDevice::GetInstance().GetCompletedFenceCounter();
  while (end != m_tracked_fences.end() && completed_counter >= end->first)
  {
    m_current_gpu_position = end->second;
    ++end;
  }

  if (start != end)
  {
    m_tracked_fences.erase(start, end);
    if (m_current_offset == m_current_gpu_position)
    {
      m_current_offset = 0;
      m_current_gpu_position = 0;
      m_current_space = GetCurrentSize();
    }
  }
}

bool Deko3DStreamBuffer::WaitForClearSpace(u32 num_bytes)
{
  u32 new_offset = 0;
  u32 new_space = 0;
  u32 new_gpu_position = 0;

  auto iter = m_tracked_fences.begin();
  for (; iter != m_tracked_fences.end(); ++iter)
  {
    u32 gpu_position = iter->second;
    if (m_current_offset == gpu_position)
    {
      new_offset = 0;
      new_space = GetCurrentSize();
      new_gpu_position = 0;
      break;
    }

    if (m_current_offset > gpu_position)
    {
      const u32 remaining_space_after_offset = GetCurrentSize() - m_current_offset;
      if (remaining_space_after_offset >= num_bytes)
      {
        new_offset = m_current_offset;
        new_space = GetCurrentSize() - m_current_offset;
        new_gpu_position = gpu_position;
        break;
      }

      if (gpu_position > num_bytes)
      {
        new_offset = 0;
        new_space = gpu_position - 1;
        new_gpu_position = gpu_position;
        break;
      }
    }
    else
    {
      u32 available_space_inbetween = gpu_position - m_current_offset;
      if (available_space_inbetween > num_bytes)
      {
        new_offset = m_current_offset;
        new_space = available_space_inbetween - 1;
        new_gpu_position = gpu_position;
        break;
      }
    }
  }

  if (iter == m_tracked_fences.end() || iter->first == Deko3DDevice::GetInstance().GetCurrentFenceCounter())
    return false;

  Deko3DDevice::GetInstance().WaitForFenceCounter(iter->first);
  m_tracked_fences.erase(m_tracked_fences.begin(), m_current_offset == iter->second ? m_tracked_fences.end() : ++iter);
  m_current_offset = new_offset;
  m_current_space = new_space;
  m_current_gpu_position = new_gpu_position;
  return true;
}
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_stream_buffer.h
cat > 'src/util/deko3d_stream_buffer.h' <<'PATCHEND'
#pragma once

#include "common/types.h"

#include "deko3d_memory_heap.h"
#include <deque>
#include <memory>

class Deko3DDevice;

class Deko3DStreamBuffer
{
public:
  ~Deko3DStreamBuffer();

  ALWAYS_INLINE bool IsValid() const { return m_buffer.size > 0; }
  ALWAYS_INLINE Deko3DMemoryHeap::Allocation GetBuffer() const { return m_buffer; }
  ALWAYS_INLINE const Deko3DMemoryHeap::Allocation* GetBufferPointer() const { return &m_buffer; }
  ALWAYS_INLINE u8* GetHostPointer() const { return m_host_pointer; }
  ALWAYS_INLINE u8* GetCurrentHostPointer() const { return m_host_pointer + m_current_offset; }
  ALWAYS_INLINE u32 GetCurrentSize() const { return m_buffer.size; }
  ALWAYS_INLINE u32 GetCurrentSpace() const { return m_current_space; }
  ALWAYS_INLINE u32 GetCurrentOffset() const { return m_current_offset; }
  ALWAYS_INLINE DkGpuAddr GetCurrentPointer() const { return m_pointer + m_current_offset; }
  ALWAYS_INLINE DkGpuAddr GetPointer() const { return m_pointer; }

  bool ReserveMemory(u32 num_bytes, u32 alignment);
  void CommitMemory(u32 final_num_bytes);

  void UpdateCurrentFencePosition();
  void UpdateGPUPosition();

  static std::unique_ptr<Deko3DStreamBuffer> Create(u32 size);
private:
  Deko3DStreamBuffer(Deko3DMemoryHeap::Allocation buffer);

  bool WaitForClearSpace(u32 num_bytes);

  u32 m_current_offset = 0;
  u32 m_current_space = 0;
  u32 m_current_gpu_position = 0;
  Deko3DMemoryHeap::Allocation m_buffer;

  u8* m_host_pointer = nullptr;
  DkGpuAddr m_pointer = DK_GPU_ADDR_INVALID;

  std::deque<std::pair<u64, u32>> m_tracked_fences;
};
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_texture.cpp
cat > 'src/util/deko3d_texture.cpp' <<'PATCHEND'
// SPDX-FileCopyrightText: 2019-2024 Connor McLaughlin <stenzek@gmail.com>
// SPDX-License-Identifier: CC-BY-NC-ND-4.0

#include "deko3d_texture.h"

#include "deko3d_device.h"
#include "deko3d_stream_buffer.h"

#include "common/align.h"
#include "common/assert.h"
#include "common/log.h"
#include "common/string_util.h"

#include <cstdio>

LOG_CHANNEL(GPUDevice);

#pragma GCC diagnostic push
#pragma GCC diagnostic error "-Wswitch-enum"
static DkImageFormat ToDkImageFormat(GPUTextureFormat fmt)
{
  switch (fmt)
  {
    case GPUTextureFormat::Unknown: return DkImageFormat_None;
    case GPUTextureFormat::RGBA8:   return DkImageFormat_RGBA8_Unorm;
    case GPUTextureFormat::BGRA8:   return DkImageFormat_BGRA8_Unorm;
    case GPUTextureFormat::RGB565:  return DkImageFormat_BGR565_Unorm;
    case GPUTextureFormat::RGB5A1:  return DkImageFormat_BGR5A1_Unorm;
    case GPUTextureFormat::A1BGR5:  return DkImageFormat_None;
    case GPUTextureFormat::R8:      return DkImageFormat_R8_Unorm;
    case GPUTextureFormat::D16:     return DkImageFormat_Z16;
    case GPUTextureFormat::D24S8:   return DkImageFormat_Z24S8;
    case GPUTextureFormat::D32F:    return DkImageFormat_ZF32;
    case GPUTextureFormat::D32FS8:  return DkImageFormat_ZF32_X24S8;
    case GPUTextureFormat::R16:     return DkImageFormat_R16_Unorm;
    case GPUTextureFormat::R16I:    return DkImageFormat_R16_Sint;
    case GPUTextureFormat::R16U:    return DkImageFormat_R16_Uint;
    case GPUTextureFormat::R16F:    return DkImageFormat_R16_Float;
    case GPUTextureFormat::R32I:    return DkImageFormat_R32_Sint;
    case GPUTextureFormat::R32U:    return DkImageFormat_R32_Uint;
    case GPUTextureFormat::R32F:    return DkImageFormat_R32_Float;
    case GPUTextureFormat::RG8:     return DkImageFormat_RG8_Unorm;
    case GPUTextureFormat::RG16:    return DkImageFormat_RG16_Unorm;
    case GPUTextureFormat::RG16F:   return DkImageFormat_RG16_Float;
    case GPUTextureFormat::RG32F:   return DkImageFormat_RG32_Float;
    case GPUTextureFormat::RGBA16:  return DkImageFormat_RGBA16_Unorm;
    case GPUTextureFormat::RGBA16F: return DkImageFormat_RGBA16_Float;
    case GPUTextureFormat::RGBA32F: return DkImageFormat_RGBA32_Float;
    case GPUTextureFormat::RGB10A2: return DkImageFormat_RGB10A2_Unorm;
    case GPUTextureFormat::SRGBA8:  return DkImageFormat_RGBA8_Unorm_sRGB;
    case GPUTextureFormat::BC1:     return DkImageFormat_RGBA_BC1;
    case GPUTextureFormat::BC2:     return DkImageFormat_RGBA_BC2;
    case GPUTextureFormat::BC3:     return DkImageFormat_RGBA_BC3;
    case GPUTextureFormat::BC7:     return DkImageFormat_RGBA_BC7_Unorm;
    case GPUTextureFormat::MaxCount: break;
  }
  return DkImageFormat_None;
}

bool Deko3DTextureFormatSupported(GPUTextureFormat fmt)
{
  switch (fmt)
  {
    case GPUTextureFormat::Unknown:
    case GPUTextureFormat::A1BGR5:
    case GPUTextureFormat::SRGBA8:
    case GPUTextureFormat::BC1:
    case GPUTextureFormat::BC2:
    case GPUTextureFormat::BC3:
    case GPUTextureFormat::BC7:
    case GPUTextureFormat::MaxCount:
      return false;
    case GPUTextureFormat::RGBA8:
    case GPUTextureFormat::BGRA8:
    case GPUTextureFormat::RGB565:
    case GPUTextureFormat::RGB5A1:
    case GPUTextureFormat::R8:
    case GPUTextureFormat::D16:
    case GPUTextureFormat::D24S8:
    case GPUTextureFormat::D32F:
    case GPUTextureFormat::D32FS8:
    case GPUTextureFormat::R16:
    case GPUTextureFormat::R16I:
    case GPUTextureFormat::R16U:
    case GPUTextureFormat::R16F:
    case GPUTextureFormat::R32I:
    case GPUTextureFormat::R32U:
    case GPUTextureFormat::R32F:
    case GPUTextureFormat::RG8:
    case GPUTextureFormat::RG16:
    case GPUTextureFormat::RG16F:
    case GPUTextureFormat::RG32F:
    case GPUTextureFormat::RGBA16:
    case GPUTextureFormat::RGBA16F:
    case GPUTextureFormat::RGBA32F:
    case GPUTextureFormat::RGB10A2:
      return true;
  }
  return false;
}
#pragma GCC diagnostic pop

std::unique_ptr<Deko3DTexture> Deko3DTexture::Create(u32 width, u32 height, u32 layers, u32 levels, u32 samples,
                                                     Type type, GPUTextureFormat format, uint32_t flags)
{
  DkImageType dk_image_type;
  if (layers > 1)
    dk_image_type = samples > 1 ? DkImageType_2DMSArray : DkImageType_2DArray;
  else
    dk_image_type = samples > 1 ? DkImageType_2DMS : DkImageType_2D;

  Deko3DDevice& dev = Deko3DDevice::GetInstance();

  DkImageFormat dk_fmt = ToDkImageFormat(format);

  dk::ImageLayout layout;
  dk::ImageLayoutMaker{dev.GetDkDevice()}
    .setDimensions(width, height, layers)
    .setMipLevels(levels)
    .setType(dk_image_type)
    .setMsMode(static_cast<DkMsMode>(__builtin_ctz(samples)))
    .setFormat(dk_fmt)
    .setFlags(flags)
    .initialize(layout);

  auto memory = dev.GetTextureHeap().Alloc(layout.getSize(), layout.getAlignment());

  return std::unique_ptr<Deko3DTexture>(
    new Deko3DTexture(width, height, layers, levels, samples, type, format, layout, memory));
}

Deko3DTexture::Deko3DTexture(u32 width, u32 height, u32 layers, u32 levels, u32 samples, Type type,
                             GPUTextureFormat format, const dk::ImageLayout& layout,
                             const Deko3DMemoryHeap::Allocation& memory)
  : GPUTexture(static_cast<u16>(width), static_cast<u16>(height), static_cast<u8>(layers), static_cast<u8>(levels),
               static_cast<u8>(samples), type, format, GPUTexture::Flags::None),
    m_memory(memory)
{
  auto& heap = Deko3DDevice::GetInstance().GetTextureHeap();
  m_image.initialize(layout, heap.GetMemBlock(), m_memory.offset);

  dk::ImageView view{m_image};
  m_descriptor.initialize(view);
}

Deko3DTexture::~Deko3DTexture()
{
  if (m_memory.size)
    Destroy(true);
}

void Deko3DTexture::SetDebugName(std::string_view name)
{
}

void Deko3DTexture::Destroy(bool defer)
{
  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  dev.UnbindTexture(this);

  if (defer)
    dev.DeferedFree(dev.GetTextureHeap(), m_memory);
  else
    dev.GetTextureHeap().Free(m_memory);

  m_memory = {};
}

void Deko3DTexture::MakeReadyForSampling()
{
  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  if (dev.GetCurrentBarrierCounter() == m_barrier_counter)
  {
    dk::CmdBuf cmd = dev.GetCurrentCommandBuffer();
    cmd.barrier(DkBarrier_Fragments, DkInvalidateFlags_Image);
    dev.IncreaseBarrierCounter();
  }
}

dk::CmdBuf Deko3DTexture::GetCommandBufferForUpdate()
{
  return Deko3DDevice::GetInstance().GetCurrentCommandBuffer();
}

void Deko3DTexture::CopyTextureDataForUpload(void* dst, const void* src, u32 width, u32 height, u32 pitch,
                                             u32 upload_pitch) const
{
  StringUtil::StrideMemCpy(dst, upload_pitch, src, pitch, GetPixelSize() * width, height);
}

Deko3DMemoryHeap::Allocation Deko3DTexture::AllocateUploadStagingBuffer(const void* data, u32 pitch, u32 upload_pitch,
                                                                        u32 width, u32 height) const
{
  const u32 size = upload_pitch * height;
  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  auto buf = dev.GetGeneralHeap().Alloc(size, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT);

  dev.DeferedFree(dev.GetGeneralHeap(), buf);

  CopyTextureDataForUpload(dev.GetGeneralHeap().CPUPointer<void>(buf), data, width, height, pitch, upload_pitch);
  return buf;
}

void Deko3DTexture::UpdateFromBuffer(dk::CmdBuf cmdbuf, u32 x, u32 y, u32 width, u32 height, u32 layer, u32 level,
                                     u32 pitch, DkGpuAddr buffer)
{
  dk::ImageView view{m_image};
  view.setMipLevels(level);
  cmdbuf.copyBufferToImage(DkCopyBuf{buffer, pitch, 0}, view, DkImageRect{x, y, layer, width, height, 1});
}

bool Deko3DTexture::Update(u32 x, u32 y, u32 width, u32 height, const void* data, u32 pitch, u32 layer, u32 level)
{
  DebugAssert(layer < m_layers && level < m_levels);
  DebugAssert((x + width) <= GetMipWidth(level) && (y + height) <= GetMipHeight(level));

  const u32 upload_pitch = Common::AlignUpPow2(pitch, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT);
  const u32 required_size = height * upload_pitch;
  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  Deko3DStreamBuffer* sb = dev.GetTextureUploadBuffer();

  Deko3DMemoryHeap::Allocation buffer;
  u32 buffer_offset;
  if (required_size > (sb->GetCurrentSize() / 2))
  {
    buffer_offset = 0;
    buffer = AllocateUploadStagingBuffer(data, pitch, upload_pitch, width, height);
  }
  else
  {
    if (!sb->ReserveMemory(required_size, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT))
    {
      dev.SubmitCommandBuffer(false, "While waiting for %u bytes in texture upload buffer", required_size);
      if (!sb->ReserveMemory(required_size, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT))
      {
        ERROR_LOG("Failed to reserve texture upload memory ({} bytes).", required_size);
        return false;
      }
    }
    buffer = sb->GetBuffer();
    buffer_offset = sb->GetCurrentOffset();
    CopyTextureDataForUpload(sb->GetCurrentHostPointer(), data, width, height, pitch, upload_pitch);
    sb->CommitMemory(required_size);
  }

  GPUDevice::GetStatistics().buffer_streamed += required_size;
  GPUDevice::GetStatistics().num_uploads++;

  dk::CmdBuf cmd = GetCommandBufferForUpdate();

  if (m_type == Type::RenderTarget)
  {
    if (m_state == State::Cleared && (x != 0 || y != 0 || width != m_width || height != m_height))
      dev.CommitClear(cmd, this);
    else
      m_state = State::Dirty;
  }

  UpdateFromBuffer(cmd, x, y, width, height, layer, level, upload_pitch,
                   dev.GetGeneralHeap().GPUPointer(buffer) + buffer_offset);
  return true;
}

bool Deko3DTexture::Map(void** map, u32* map_stride, u32 x, u32 y, u32 width, u32 height, u32 layer, u32 level)
{
  if ((x + width) > GetMipWidth(level) || (y + height) > GetMipHeight(level) || layer > m_layers || level > m_levels)
    return false;

  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  if (m_state == GPUTexture::State::Cleared && (x != 0 || y != 0 || width != m_width || height != m_height))
    dev.CommitClear(GetCommandBufferForUpdate(), this);

  const u32 aligned_pitch = Common::AlignUpPow2(width * GetPixelSize(), DK_IMAGE_LINEAR_STRIDE_ALIGNMENT);
  const u32 req_size = height * aligned_pitch;
  Deko3DStreamBuffer* sb = dev.GetTextureUploadBuffer();
  if (req_size >= (sb->GetCurrentSize() / 2))
    return false;

  if (!sb->ReserveMemory(req_size, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT))
  {
    dev.SubmitCommandBuffer(false, "While waiting for %u bytes in texture upload buffer", req_size);
    if (!sb->ReserveMemory(req_size, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT))
      Panic("Failed to reserve texture upload memory");
  }

  *map = sb->GetCurrentHostPointer();
  *map_stride = aligned_pitch;
  m_map_x = static_cast<u16>(x);
  m_map_y = static_cast<u16>(y);
  m_map_width = static_cast<u16>(width);
  m_map_height = static_cast<u16>(height);
  m_map_layer = static_cast<u8>(layer);
  m_map_level = static_cast<u8>(level);
  m_state = GPUTexture::State::Dirty;
  return true;
}

void Deko3DTexture::Unmap()
{
  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  Deko3DStreamBuffer* sb = dev.GetTextureUploadBuffer();
  const u32 aligned_pitch = Common::AlignUpPow2(m_map_width * GetPixelSize(), DK_IMAGE_LINEAR_STRIDE_ALIGNMENT);
  const u32 req_size = m_map_height * aligned_pitch;
  const u32 offset = sb->GetCurrentOffset();
  sb->CommitMemory(req_size);

  GPUDevice::GetStatistics().buffer_streamed += req_size;
  GPUDevice::GetStatistics().num_uploads++;

  dk::CmdBuf cmd = GetCommandBufferForUpdate();
  UpdateFromBuffer(cmd, m_map_x, m_map_y, m_map_width, m_map_height, m_map_layer, m_map_level, aligned_pitch,
                   dev.GetGeneralHeap().GPUPointer(sb->GetBuffer()) + offset);

  m_map_x = m_map_y = m_map_width = m_map_height = 0;
  m_map_layer = m_map_level = 0;
}


Deko3DSampler::Deko3DSampler(const dk::SamplerDescriptor& descriptor) : m_descriptor(descriptor) {}

Deko3DSampler::~Deko3DSampler()
{
  Deko3DDevice::GetInstance().UnbindTextureSampler(this);
}

void Deko3DSampler::SetDebugName(std::string_view name) {}


Deko3DTextureBuffer::Deko3DTextureBuffer(GPUTextureBuffer::Format format, u32 size_in_elements,
                                         std::unique_ptr<Deko3DStreamBuffer> buffer, const dk::ImageLayout& layout)
  : GPUTextureBuffer(format, size_in_elements), m_buffer(std::move(buffer))
{
  m_image.initialize(layout, Deko3DDevice::GetInstance().GetGeneralHeap().GetMemBlock(), m_buffer->GetBuffer().offset);
}

Deko3DTextureBuffer::~Deko3DTextureBuffer()
{
  Deko3DDevice::GetInstance().UnbindTextureBuffer(this);
}

void Deko3DTextureBuffer::SetDebugName(std::string_view name) {}

void* Deko3DTextureBuffer::Map(u32 required_elements)
{
  const u32 esize = GetElementSize(m_format);
  const u32 req_size = esize * required_elements;
  if (!m_buffer->ReserveMemory(req_size, esize))
  {
    Deko3DDevice::GetInstance().SubmitCommandBuffer(false, "out of space in texture buffer");
    if (!m_buffer->ReserveMemory(req_size, esize))
      Panic("Failed to allocate texture buffer space.");
  }
  m_current_position = m_buffer->GetCurrentOffset() / esize;
  return m_buffer->GetCurrentHostPointer();
}

void Deko3DTextureBuffer::Unmap(u32 used_elements)
{
  const u32 size = GetElementSize(m_format) * used_elements;
  GPUDevice::GetStatistics().buffer_streamed += size;
  GPUDevice::GetStatistics().num_uploads++;
  m_buffer->CommitMemory(size);
}


Deko3DDownloadTexture::Deko3DDownloadTexture(u32 width, u32 height, GPUTextureFormat format, bool is_imported,
                                             Deko3DMemoryHeap::Allocation buffer, const u8* map_ptr, u32 map_pitch)
  : GPUDownloadTexture(width, height, format, is_imported), m_buffer(buffer), m_copy_fence_counter(0)
{
  m_map_pointer = map_ptr;
  m_current_pitch = map_pitch;
}

Deko3DDownloadTexture::~Deko3DDownloadTexture()
{
  Deko3DDevice::GetInstance().DeferedFree(Deko3DDevice::GetInstance().GetGeneralHeap(), m_buffer);
}

std::unique_ptr<Deko3DDownloadTexture> Deko3DDownloadTexture::Create(u32 width, u32 height, GPUTextureFormat format,
                                                                     void* memory, size_t memory_size, u32 memory_pitch)
{
  DebugAssertMsg(!memory, "Importing buffer for download textures not supported on deko3D.");

  Deko3DDevice& dev = Deko3DDevice::GetInstance();

  const u32 map_pitch = Common::AlignUpPow2(GPUTexture::CalcUploadPitch(format, width),
                                            static_cast<u32>(DK_IMAGE_LINEAR_STRIDE_ALIGNMENT));
  const u32 buffer_size = map_pitch * height;

  Deko3DMemoryHeap::Allocation buffer = dev.GetGeneralHeap().Alloc(buffer_size, DK_IMAGE_LINEAR_STRIDE_ALIGNMENT);

  return std::unique_ptr<Deko3DDownloadTexture>(new Deko3DDownloadTexture(
    width, height, format, false, buffer, dev.GetGeneralHeap().CPUPointer<u8>(buffer), map_pitch));
}

void Deko3DDownloadTexture::CopyFromTexture(u32 dst_x, u32 dst_y, GPUTexture* src, u32 src_x, u32 src_y, u32 width,
                                            u32 height, u32 src_layer, u32 src_level, bool use_transfer_pitch)
{
  Deko3DTexture* T = static_cast<Deko3DTexture*>(src);
  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  dk::CmdBuf cmdbuf = dev.GetCurrentCommandBuffer();


  dev.CommitClear(cmdbuf, T);

  GPUDevice::GetStatistics().num_downloads++;

  dk::ImageView src_view{T->GetImage()};
  if (T->GetFormat() == GPUTextureFormat::D16)
    src_view.setFormat(DkImageFormat_R16_Uint);

  cmdbuf.copyImageToBuffer(src_view, DkImageRect{src_x, src_y, 0, width, height, 1},
                           DkCopyBuf{dev.GetGeneralHeap().GPUPointer(m_buffer) + dst_y * m_current_pitch +
                                       dst_x * GPUTexture::GetPixelSize(m_format),
                                     m_current_pitch, 0});
  cmdbuf.barrier(DkBarrier_Primitives, DkInvalidateFlags_L2Cache);

  m_copy_fence_counter = dev.GetCurrentFenceCounter();
  m_needs_flush = true;
}

bool Deko3DDownloadTexture::Map(u32 x, u32 y, u32 width, u32 height)
{
  return true;
}

void Deko3DDownloadTexture::Unmap()
{
}

void Deko3DDownloadTexture::Flush()
{
  if (!m_needs_flush)
    return;

  Deko3DDevice& dev = Deko3DDevice::GetInstance();
  if (dev.GetCompletedFenceCounter() >= m_copy_fence_counter)
  {
    m_needs_flush = false;
    return;
  }

  if (dev.GetCurrentFenceCounter() == m_copy_fence_counter)
    dev.SubmitCommandBuffer(true, "download flush");
  else
    dev.WaitForFenceCounter(m_copy_fence_counter);

  m_needs_flush = false;
}

void Deko3DDownloadTexture::SetDebugName(std::string_view name) {}
PATCHEND
mkdir -p 'src/util'
# Add: src/util/deko3d_texture.h
cat > 'src/util/deko3d_texture.h' <<'PATCHEND'
// SPDX-FileCopyrightText: 2019-2022 Connor McLaughlin <stenzek@gmail.com>
// SPDX-License-Identifier: (GPL-3.0 OR CC-BY-NC-ND-4.0)

#pragma once
#include "gpu_device.h"
#include "gpu_texture.h"
#include <tuple>

#include <deko3d.hpp>

#include "deko3d_memory_heap.h"

class Deko3DDevice;
class Deko3DStreamBuffer;

bool Deko3DTextureFormatSupported(GPUTextureFormat fmt);

class Deko3DTexture final : public GPUTexture
{
  friend Deko3DDevice;

public:
  ~Deko3DTexture();

  void Destroy(bool defer);

  bool Update(u32 x, u32 y, u32 width, u32 height, const void* data, u32 pitch, u32 layer = 0, u32 level = 0) override;
  bool Map(void** map, u32* map_stride, u32 x, u32 y, u32 width, u32 height, u32 layer = 0, u32 level = 0) override;
  void Unmap() override;

  void SetDebugName(std::string_view name);
  void GenerateMipmaps() override {}

  static std::unique_ptr<Deko3DTexture> Create(u32 width, u32 height, u32 layers, u32 levels, u32 samples, Type type,
                                               GPUTextureFormat format, uint32_t flags);

  ALWAYS_INLINE const dk::Image& GetImage() const { return m_image; }
  ALWAYS_INLINE const dk::ImageDescriptor& GetDescriptor() const { return m_descriptor; }

  ALWAYS_INLINE u64 GetBarrierCounter() const { return m_barrier_counter; }
  ALWAYS_INLINE void SetBarrierCounter(u64 counter) { m_barrier_counter = counter; }

  ALWAYS_INLINE u64 GetDescriptorFence() const { return m_descriptor_fence; }
  ALWAYS_INLINE void SetDescriptorFence(u64 counter) { m_descriptor_fence = counter; }

  ALWAYS_INLINE u32 GetDescriptorIdx() const { return m_descriptor_idx; }
  ALWAYS_INLINE void setDescriptorIdx(u32 idx) { m_descriptor_idx = idx; }

  void MakeReadyForSampling() override;
private:
  Deko3DTexture(u32 width, u32 height, u32 layers, u32 levels, u32 samples, Type type, GPUTextureFormat format,
                const dk::ImageLayout& layout, const Deko3DMemoryHeap::Allocation& memory);

  dk::CmdBuf GetCommandBufferForUpdate();

  void CopyTextureDataForUpload(void* dst, const void* src, u32 width, u32 height, u32 pitch, u32 upload_pitch) const;
  Deko3DMemoryHeap::Allocation AllocateUploadStagingBuffer(const void* data, u32 pitch, u32 upload_pitch, u32 width,
                                                           u32 height) const;
  void UpdateFromBuffer(dk::CmdBuf cmdbuf, u32 x, u32 y, u32 width, u32 height, u32 layer, u32 level, u32 pitch,
                        DkGpuAddr buffer);

  u64 m_barrier_counter = 0;

  u64 m_descriptor_fence = std::numeric_limits<u64>::max();
  u32 m_descriptor_idx;

  u32 m_map_offset = 0;
  u16 m_map_x = 0;
  u16 m_map_y = 0;
  u16 m_map_width = 0;
  u16 m_map_height = 0;
  u8 m_map_layer = 0;
  u8 m_map_level = 0;

  Deko3DMemoryHeap::Allocation m_memory;
  dk::Image m_image;
  dk::ImageDescriptor m_descriptor;
};

class Deko3DSampler final : public GPUSampler
{
  friend Deko3DDevice;

public:
  ~Deko3DSampler() override;

  void SetDebugName(std::string_view name);

  ALWAYS_INLINE u64 GetDescriptorFence() const { return m_descriptor_fence; }
  ALWAYS_INLINE void SetDescriptorFence(u64 counter) { m_descriptor_fence = counter; }

  ALWAYS_INLINE u32 GetDescriptorIdx() const { return m_descriptor_idx; }
  ALWAYS_INLINE void setDescriptorIdx(u32 idx) { m_descriptor_idx = idx; }

  const dk::SamplerDescriptor& GetDescriptor() const { return m_descriptor; }

private:
  Deko3DSampler(const dk::SamplerDescriptor& descriptor);

  u64 m_descriptor_fence = std::numeric_limits<u64>::max();
  u32 m_descriptor_idx;

  dk::SamplerDescriptor m_descriptor;
};

class Deko3DTextureBuffer final : public GPUTextureBuffer
{
  friend Deko3DDevice;

public:
  ~Deko3DTextureBuffer() override;

  ALWAYS_INLINE Deko3DStreamBuffer* GetBuffer() const { return m_buffer.get(); }
  ALWAYS_INLINE const dk::Image& GetImage() const { return m_image; }

  void* Map(u32 required_elements) override;
  void Unmap(u32 used_elements) override;

  void SetDebugName(std::string_view name);

  ALWAYS_INLINE u64 GetDescriptorFence() const { return m_descriptor_fence; }
  ALWAYS_INLINE void SetDescriptorFence(u64 counter) { m_descriptor_fence = counter; }

  ALWAYS_INLINE u32 GetDescriptorIdx() const { return m_descriptor_idx; }
  ALWAYS_INLINE void setDescriptorIdx(u32 idx) { m_descriptor_idx = idx; }

private:
  Deko3DTextureBuffer(GPUTextureBuffer::Format format, u32 size_in_elements, std::unique_ptr<Deko3DStreamBuffer> buffer,
                      const dk::ImageLayout& layout);

  std::unique_ptr<Deko3DStreamBuffer> m_buffer;
  dk::Image m_image;

  u64 m_descriptor_fence = std::numeric_limits<u64>::max();
  u32 m_descriptor_idx;
};


class Deko3DDownloadTexture final : public GPUDownloadTexture
{
public:
  ~Deko3DDownloadTexture() override;

  static std::unique_ptr<Deko3DDownloadTexture> Create(u32 width, u32 height, GPUTextureFormat format, void* memory,
                                                       size_t memory_size, u32 memory_pitch);

  void CopyFromTexture(u32 dst_x, u32 dst_y, GPUTexture* src, u32 src_x, u32 src_y, u32 width, u32 height,
                       u32 src_layer, u32 src_level, bool use_transfer_pitch) override;

  bool Map(u32 x, u32 y, u32 width, u32 height) override;
  void Unmap() override;

  void Flush() override;

  void SetDebugName(std::string_view name);

private:
  Deko3DDownloadTexture(u32 width, u32 height, GPUTextureFormat format, bool is_imported, Deko3DMemoryHeap::Allocation buffer,
                        const u8* map_ptr, u32 map_pitch);

  Deko3DMemoryHeap::Allocation m_buffer;
  u64 m_copy_fence_counter;
};
PATCHEND
# Modify: src/util/dyn_libpng.h
ed -s 'src/util/dyn_libpng.h' <<'PATCHEND'
44,52d
43a
  DYN_LIBPNG_APNG_FUNCTIONS(X)
.
8a

// The APNG entry points come from the libpng-apng patch, which most distributions do not apply
// to their libpng package. Their only consumer, animated_image.cpp, is excluded from the
// libretro core, and keeping them in the mandatory symbol table there would both fail to compile
// against an unpatched png.h and make DynLibPNG::Open() fail outright — costing the core all PNG
// support — on any host whose libpng lacks the exports.
#ifndef __LIBRETRO__
#define DYN_LIBPNG_APNG_FUNCTIONS(X)                                                                                   \
  X(png_set_acTL)                   /* ordinal 261 */                                                                  \
  X(png_get_num_frames)             /* ordinal 262 */                                                                  \
  X(png_get_next_frame_width)       /* ordinal 266 */                                                                  \
  X(png_get_next_frame_height)      /* ordinal 267 */                                                                  \
  X(png_get_next_frame_delay_num)   /* ordinal 270 */                                                                  \
  X(png_get_next_frame_delay_den)   /* ordinal 271 */                                                                  \
  X(png_read_frame_head)            /* ordinal 276 */                                                                  \
  X(png_write_frame_head)           /* ordinal 278 */                                                                  \
  X(png_write_frame_tail)           /* ordinal 279 */
#else
#define DYN_LIBPNG_APNG_FUNCTIONS(X)
#endif
.
wq
PATCHEND
# Modify: src/util/dyn_libs.cpp
ed -s 'src/util/dyn_libs.cpp' <<'PATCHEND'
268,274s/^  //
276s/^                      /                    /
277s/^                    /  /
370a
#endif // __LIBRETRO__
.
304a
#ifndef __LIBRETRO__
.
302a
#endif
.
297a
#if defined(__LIBRETRO__) && (defined(__ANDROID__) || defined(__APPLE__) || defined(_WIN32) || defined(GOOSE_LIBRETRO_STATIC_DEPS))
  static bool s_spirv_cross_initialized = false;
  if (s_spirv_cross_initialized)
    return true;

#define ASSIGN_FUNC(F) g_dyn_spirv_cross.F = &::F;
  DYN_SPIRV_CROSS_FUNCTIONS(ASSIGN_FUNC)
  DYN_SPIRV_CROSS_HLSL_FUNCTIONS(ASSIGN_FUNC)
  DYN_SPIRV_CROSS_MSL_FUNCTIONS(ASSIGN_FUNC)
#undef ASSIGN_FUNC

  s_spirv_cross_initialized = true;
  return true;
#else
.
277a

  return true;
#endif
.
276a
                  }))
  {
    return false;
  }

  std::call_once(s_locals.shaderc_optional_init_flag, []() {
    s_locals.shaderc_library.ResolveSymbols(s_shaderc_optional_symbols);
    if (!g_dyn_shaderc.shaderc_compilation_status_to_string)
      g_dyn_shaderc.shaderc_compilation_status_to_string = &shaderc_compilation_status_to_string_fallback;
.
266,267d
265a
  static constexpr DynLibCandidate candidates[] = {{"shaderc_shared", -1}, {"shaderc_shared", 1}, {"shaderc", 1}};

  if (!LoadDynLib(candidates, s_locals.shaderc_library, s_locals.shaderc_init_flag, s_shaderc_symbols, error,
                  [](Error* const error) {
.
262a
#if defined(__LIBRETRO__) && (defined(__ANDROID__) || defined(__APPLE__) || defined(_WIN32) || defined(GOOSE_LIBRETRO_STATIC_DEPS))
  if (compiler)
    return true;

#define ASSIGN_FUNC(F) g_dyn_shaderc.F = &::F;
  DYN_SHADERC_FUNCTIONS(ASSIGN_FUNC)
#undef ASSIGN_FUNC

  g_dyn_shaderc.shaderc_compilation_status_to_string = shaderc_compilation_status_to_string_fallback;
  g_dyn_shaderc.shaderc_optimize_spv = nullptr;
  g_dyn_shaderc.shaderc_compile_options_set_generate_nonsemantic_debug_info = nullptr;
  g_dyn_shaderc.shaderc_compile_options_set_generate_nonsemantic_debug_source = nullptr;

  compiler = g_dyn_shaderc.shaderc_compiler_initialize();
  if (!compiler)
  {
    Error::SetStringView(error, "shaderc_compiler_initialize() failed");
    return false;
  }

  return true;
#else
.
260a
static const DynamicLibrary::OptionalSymbolTable s_shaderc_optional_symbols[] = {
#define RESOLVE_SYMBOL(F) {#F, (void**)&g_dyn_shaderc.F, false},
  DYN_SHADERC_OPTIONAL_FUNCTIONS(RESOLVE_SYMBOL)
#undef RESOLVE_SYMBOL
};

static const char* shaderc_compilation_status_to_string_fallback(shaderc_compilation_status status)
{
  switch (status)
  {
    case shaderc_compilation_status_success: return "success";
    case shaderc_compilation_status_invalid_stage: return "invalid stage";
    case shaderc_compilation_status_compilation_error: return "compilation error";
    case shaderc_compilation_status_internal_error: return "internal error";
    case shaderc_compilation_status_null_result_object: return "null result object";
    case shaderc_compilation_status_invalid_assembly: return "invalid assembly";
    case shaderc_compilation_status_validation_error: return "validation error";
    case shaderc_compilation_status_transformation_error: return "transformation error";
    case shaderc_compilation_status_configuration_error: return "configuration error";
    default: return "unknown error";
  }
}

.
253a
#endif // __LIBRETRO__
.
224a
#ifndef __LIBRETRO__
.
162a
#endif // __LIBRETRO__
.
133a
static bool LoadDynLib(const char* libname, int major_version, DynamicLibrary& dynlib, std::once_flag& once_flag,
                       std::span<const DynamicLibrary::SymbolTable> symbols, Error* const error,
                       bool (*extra_loader)(Error* const) = nullptr)
{
  const DynLibCandidate candidate = {libname, major_version};
  return LoadDynLib(std::span<const DynLibCandidate>(&candidate, 1), dynlib, once_flag, symbols, error, extra_loader);
}

#ifndef __LIBRETRO__
.
117,118d
116a
      if (lib.Open(DynamicLibrary::GetVersionedFilename(candidate.libname, candidate.major_version).c_str(), &lerror))
      {
        opened = true;
        break;
      }
    }

    if (!opened || !lib.ResolveSymbols(symbols.data(), symbols.size(), &lerror))
    {
      ERROR_LOG("Failed to load {}: {}", candidates.front().libname, lerror.GetDescription());
      Error::SetStringFmt(error, "Failed to load {}: {}", candidates.front().libname, lerror.GetDescription());
.
114,115d
113a
    bool opened = false;
    for (const DynLibCandidate& candidate : candidates)
.
111d
110a
  const char* libname;
  int major_version;
};

static bool LoadDynLib(std::span<const DynLibCandidate> candidates, DynamicLibrary& dynlib,
                       std::once_flag& once_flag, std::span<const DynamicLibrary::SymbolTable> symbols,
                       Error* const error, bool (*extra_loader)(Error* const) = nullptr)
{
  std::call_once(once_flag, [&candidates, &dynlib, &symbols, extra_loader, error]() {
.
107,109d
106a
struct DynLibCandidate
.
104a
#endif
.
101a
#ifndef __LIBRETRO__
.
95a
#endif
.
94a
#ifndef __LIBRETRO__
.
92a
#endif
.
90a
#ifndef __LIBRETRO__
.
87a
#endif
.
85a
#ifndef __LIBRETRO__
.
82a
#endif
.
79a
#ifndef __LIBRETRO__
.
76a
  std::once_flag shaderc_optional_init_flag;
.
74a
#endif
.
70a
#ifndef __LIBRETRO__
.
64a
#endif
.
60a
#ifndef __LIBRETRO__
.
52a
#endif
.
49a
#ifndef __LIBRETRO__
.
48a
#endif
.
46a
#ifndef __LIBRETRO__
.
44a
#endif
.
41a
#ifndef __LIBRETRO__
.
40a
#endif
.
38a
#ifndef __LIBRETRO__
.
35a
#endif
.
34a
#ifndef __LIBRETRO__
.
32a
#endif
.
30a
#ifndef __LIBRETRO__
.
27a
#endif
.
25a
#ifndef __LIBRETRO__
.
13a
#endif
.
12a
#ifndef __LIBRETRO__
.
10a
#endif
.
7a
#ifndef __LIBRETRO__
.
4a
#endif
.
3a
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/util/dyn_shaderc.h
ed -s 'src/util/dyn_shaderc.h' <<'PATCHEND'
32a
  DYN_SHADERC_OPTIONAL_FUNCTIONS(ADD_FUNC)
.
26d
25a
  X(shaderc_result_get_error_message)

// Optional functions: DuckStation's custom extensions, and the non-semantic debug info options that only recent
// shaderc releases have. Loaded opportunistically; fallback implementations used when not available.
#define DYN_SHADERC_OPTIONAL_FUNCTIONS(X)                                                                              \
  X(shaderc_compile_options_set_generate_nonsemantic_debug_info)                                                       \
  X(shaderc_compile_options_set_generate_nonsemantic_debug_source)                                                     \
  X(shaderc_compilation_status_to_string)                                                                              \
.
19d
15,16d
7a
// Standard shaderc functions — required, present in all shaderc builds.
.
6a
#include "shaderc_compat.h"
.
wq
PATCHEND
# Modify: src/util/gpu_device.cpp
ed -s 'src/util/gpu_device.cpp' <<'PATCHEND'
1730d
1729a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1606d
1605a
    // Only present in recent shaderc releases, so optional when using system shaderc.
    if (nonsemantic_debug_info && g_dyn_shaderc.shaderc_compile_options_set_generate_nonsemantic_debug_info &&
        g_dyn_shaderc.shaderc_compile_options_set_generate_nonsemantic_debug_source)
.
1545a

  // System shaderc doesn't provide DuckStation's custom optimizer.
  if (!g_dyn_shaderc.shaderc_optimize_spv)
  {
    Error::SetStringView(error, "shaderc_optimize_spv not available (system shaderc)");
    return ret;
  }
.
1510a
#endif

#ifdef __SWITCH__
    case RenderAPI::Deko3D:
      return std::make_unique<Deko3DDevice>();
.
1500d
1499a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
549,550d
548a
      WARNING_LOG("Non-standard GPU device flags: {}", message);
.
494d
493a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
49a
#endif

#ifdef __SWITCH__
#include "deko3d_device.h"
.
35d
34a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
31d
10d
wq
PATCHEND
# Modify: src/util/gpu_types.h
ed -s 'src/util/gpu_types.h' <<'PATCHEND'
16d
15a
  Metal,
  Deko3D
.
wq
PATCHEND
# Modify: src/util/http_cache.h
ed -s 'src/util/http_cache.h' <<'PATCHEND'
85a

#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "http_cache_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/util'
# Add: src/util/http_cache_libretro.h
cat > 'src/util/http_cache_libretro.h' <<'PATCHEND'
#pragma once

namespace HTTPCache {

inline void Shutdown() {}
inline void PollRequests() {}

} // namespace HTTPCache
PATCHEND
mkdir -p 'src/util'
# Add: src/util/http_downloader_stub.cpp
cat > 'src/util/http_downloader_stub.cpp' <<'PATCHEND'

#include "http_downloader.h"

namespace HTTPDownloader {

void Shutdown()
{
}

void PollRequests()
{
}

} // namespace HTTPDownloader
PATCHEND
# Modify: src/util/image.cpp
ed -s 'src/util/image.cpp' <<'PATCHEND'
520a
#endif
.
431a
#ifndef __LIBRETRO__
.
26d
25a
#endif
.
24a
#include <limits>
#ifndef __LIBRETRO__
.
wq
PATCHEND
# Modify: src/util/imgui_manager.h
ed -s 'src/util/imgui_manager.h' <<'PATCHEND'
276a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "imgui_manager_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/util'
# Add: src/util/imgui_manager_libretro.h
cat > 'src/util/imgui_manager_libretro.h' <<'PATCHEND'
#pragma once

#include "common/types.h"

#include <string>
#include <string_view>

class Error;
class SettingsInterface;
struct WindowInfo;

namespace Host {

using AuxiliaryRenderWindowHandle = void*;
using AuxiliaryRenderWindowUserData = void*;

inline void BeginTextInput() {}
inline void EndTextInput() {}
#ifndef __ANDROID__
inline bool CreateAuxiliaryRenderWindow(s32, s32, u32, u32, std::string_view,
                                        std::string_view, AuxiliaryRenderWindowUserData,
                                        AuxiliaryRenderWindowHandle*, WindowInfo*, Error*) { return false; }
inline void DestroyAuxiliaryRenderWindow(AuxiliaryRenderWindowHandle, s32* = nullptr, s32* = nullptr,
                                         u32* = nullptr, u32* = nullptr) {}
#endif

inline void OnMediaCaptureStarted() {}
inline void OnMediaCaptureStopped() {}

} // namespace Host

namespace ImGuiManager {

inline void SetSoftwareCursor(u32, std::string, float, u32 = 0xFFFFFF) {}
inline bool HasSoftwareCursor(u32) { return false; }
inline void ClearSoftwareCursor(u32) {}
inline void SetSoftwareCursorPosition(u32, float, float) {}
inline void UpdateInputOverlay() {}
inline void NewFrame(u64) {}
inline void RenderOSDMessages() {}
inline void RenderSoftwareCursors() {}
inline void SkipFrame() {}

static constexpr const char* LOGO_IMAGE_NAME = "";

inline constexpr float DEFAULT_SCREEN_MARGIN = 10.0f;

} // namespace ImGuiManager
PATCHEND
# Modify: src/util/input_manager.cpp
ed -s 'src/util/input_manager.cpp' <<'PATCHEND'
1574s/ || ImGuiManager::HasSoftwareCursor(0)//
2752d
2751a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
2668d
2667a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
2424d
2423a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1947,1948d
1946a
    INFO_LOG("Controller {} disconnected.", identifier);
.
1945d
1944a
  if (System::IsValid())
.
1931,1934d
1907,1908d
1906a
    INFO_LOG("Controller {} connected.", identifier);
.
1749a
#endif
.
1747a
#ifndef __LIBRETRO__
.
1610d
1609a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1553d
1552a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1471d
1470a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1448d
1447a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1418,1422d
1402d
1401a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
1377,1393d
903a
#endif
.
895a
#ifdef __LIBRETRO__
  return;
#else
.
774d
773a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
751d
750a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
213d
212a
#elif defined(__linux__) || defined(__SWITCH__)
.
180d
179a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
121d
120a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
45d
44a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
5d
wq
PATCHEND
# Modify: src/util/input_manager.cpp (FreeBSD)
ed -s 'src/util/input_manager.cpp' <<'PATCHEND'
/^static constexpr const std::array s_key_code_data = {/;/usb_key_code_data\.inl/s/^#elif defined(__linux__) || defined(__SWITCH__)$/& || defined(__FreeBSD__)/
wq
PATCHEND
# Modify: src/util/input_manager.h
ed -s 'src/util/input_manager.h' <<'PATCHEND'
32d
31a
#if defined(_WIN32) && !defined(__LIBRETRO__)
.
wq
PATCHEND
truncate -s -1 'src/util/input_manager.h'
# Modify: src/util/input_manager_private.h
ed -s 'src/util/input_manager_private.h' <<'PATCHEND'
128a
#endif
.
117a
#ifdef __LIBRETRO__
inline void OnInputDeviceConnected(InputBindingKey, std::string_view, std::string_view) {}
inline void OnInputDeviceDisconnected(InputBindingKey, std::string_view) {}
inline void SetMouseMode(bool, bool) {}
inline std::optional<WindowInfo> GetTopLevelWindowInfo() { return std::nullopt; }
#else
.
wq
PATCHEND
# Modify: src/util/media_capture.cpp
ed -s 'src/util/media_capture.cpp' <<'PATCHEND'
35s/M/m/
wq
PATCHEND
# Modify: src/util/media_capture.h
ed -s 'src/util/media_capture.h' <<'PATCHEND'
89a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "media_capture_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/util'
# Add: src/util/media_capture_libretro.h
cat > 'src/util/media_capture_libretro.h' <<'PATCHEND'
#pragma once

#include "common/types.h"

#include <memory>
#include <string>
#include <string_view>
#include <vector>

class Error;
class GPUTexture;
enum class GPUTextureFormat : u8;
enum class MediaCaptureBackend : u8
{
  MaxCount,
};

enum class MediaCaptureMode : u8
{
  AudioAndVideo,
  AudioOnly,
  VideoOnly,
  MaxCount,
};

class MediaCapture
{
public:
  static constexpr const char* CONFIG_SECTION_NAME = "MediaCapture";

  virtual ~MediaCapture() = default;

  static const char* GetBackendName(MediaCaptureBackend) { return ""; }
  static MediaCaptureBackend ParseBackendName(const char*) { return static_cast<MediaCaptureBackend>(0); }
  static void AdjustVideoSize(u32*, u32*) {}

  virtual bool IsCapturingAudio() const { return false; }
  virtual bool IsCapturingVideo() const { return false; }
  virtual MediaCaptureMode GetCaptureMode() const { return MediaCaptureMode::AudioAndVideo; }
  virtual time_t GetElapsedTime() const { return 0; }
  virtual float GetCaptureThreadUsage() const { return 0.0f; }
  virtual float GetCaptureThreadTime() const { return 0.0f; }
  virtual float GetVideoFPS() const { return 0.0f; }
  virtual u32 GetVideoWidth() const { return 0; }
  virtual u32 GetVideoHeight() const { return 0; }
  virtual std::string GetNextCapturePath() const { return {}; }
  virtual std::string GetPath() const { return {}; }
  virtual void UpdateCaptureThreadUsage(double, double) {}
  virtual GPUTexture* GetRenderTexture() { return nullptr; }
  virtual bool DeliverVideoFrame(GPUTexture*) { return false; }
  virtual bool DeliverAudioFrames(const s16*, u32) { return false; }
  virtual bool BeginCapture(MediaCaptureMode mode, float fps, float aspect, u32 width, u32 height,
                            GPUTextureFormat texture_format, u32 sample_rate, std::string path,
                            std::string_view video_codec, u32 video_bitrate, std::string_view video_codec_args,
                            std::string_view audio_codec, u32 audio_bitrate, std::string_view audio_codec_args,
                            Error* error)
  {
    return false;
  }
  virtual bool EndCapture(Error*) { return true; }
  virtual void Flush() {}
};
PATCHEND
# Modify: src/util/opengl_context.cpp
ed -s 'src/util/opengl_context.cpp' <<'PATCHEND'
74,75s/^  //
145a
#elif (defined(__SWITCH__) || defined(__ANDROID__)) && defined(__LIBRETRO__)
  context.reset();
.
142d
141a
#if defined(_WIN32) && defined(__LIBRETRO__)
  (void)surface;
  (void)versions_to_try;
  Error::SetStringView(error, "OpenGL context creation not used in libretro build");
#elif defined(_WIN32) && !defined(_M_ARM64)
.
76,80d
68,73d
67a
    VERBOSE_LOG("Disabling GL_EXT_shader_framebuffer_fetch on Adreno");
.
34a

static void DisableBrokenExtensions(const char* gl_vendor, const char* gl_renderer, const char* gl_version);

void OpenGLContext::EnableBrokenExtensionsWorkarounds()
{
  const char* gl_vendor = reinterpret_cast<const char*>(glGetString(GL_VENDOR));
  const char* gl_renderer = reinterpret_cast<const char*>(glGetString(GL_RENDERER));
  const char* gl_version = reinterpret_cast<const char*>(glGetString(GL_VERSION));
  DisableBrokenExtensions(gl_vendor, gl_renderer, gl_version);
}
.
23a
#include "opengl_context_egl.h"
.
wq
PATCHEND
# Modify: src/util/opengl_context.h
ed -s 'src/util/opengl_context.h' <<'PATCHEND'
55a
  static void EnableBrokenExtensionsWorkarounds();

.
wq
PATCHEND
# Modify: src/util/opengl_device.cpp
ed -s 'src/util/opengl_device.cpp' <<'PATCHEND'
284,290s/^/  /
344a

#ifdef __LIBRETRO__
void OpenGLDevice::SetExternalContext(std::unique_ptr<OpenGLContext> context)
{
  m_gl_context = std::move(context);
}

void OpenGLDevice::InvalidateCachedState()
{

  m_current_fbo = 0;
  m_num_current_render_targets = 0;
  std::memset(m_current_render_targets.data(), 0, sizeof(m_current_render_targets));
  m_current_depth_target = nullptr;

  m_current_pipeline = nullptr;
  m_last_program = 0;
  m_last_vao = nullptr;

  std::memset(&m_last_blend_state, 0xFF, sizeof(m_last_blend_state));
  std::memset(&m_last_rasterization_state, 0xFF, sizeof(m_last_rasterization_state));
  std::memset(&m_last_depth_state, 0xFF, sizeof(m_last_depth_state));

  glEnable(GL_SCISSOR_TEST);
  m_last_viewport = GSVector4i::cxpr(0, 0, 1, 1);
  m_last_scissor = GSVector4i::cxpr(0, 0, 1, 1);

  m_last_texture_unit = 0;
  m_last_samplers = {};
  m_last_ssbo = 0;
}
#endif
.
290a
    }
.
283a

#ifdef __LIBRETRO__
  if (m_gl_context)
  {
    static OpenGLContext* s_glad_context;
    s_glad_context = m_gl_context.get();
    const bool loaded =
      m_gl_context->IsGLES()
        ? gladLoadGLES2([](const char* name) { return (GLADapiproc)s_glad_context->GetProcAddress(name); })
        : gladLoadGL([](const char* name) { return (GLADapiproc)s_glad_context->GetProcAddress(name); });
    if (!loaded)
    {
      ERROR_LOG("Failed to load GL functions via GLAD for external context");
      Error::SetStringView(error, "Failed to load GL functions via GLAD for external context");
      m_gl_context.reset();
      return false;
    }

    OpenGLContext::EnableBrokenExtensionsWorkarounds();
  }
  else
#endif
  {
.
wq
PATCHEND
# Modify: src/util/opengl_device.h
ed -s 'src/util/opengl_device.h' <<'PATCHEND'
148a
#ifdef __LIBRETRO__
  void SetExternalContext(std::unique_ptr<OpenGLContext> context);
  ALWAYS_INLINE GLuint GetCurrentFBO() const { return m_current_fbo; }

  void InvalidateCachedState();
#endif

.
wq
PATCHEND
# Modify: src/util/page_fault_handler.cpp
ed -s 'src/util/page_fault_handler.cpp' <<'PATCHEND'
363a

  s_installed = false;
}

#endif
.
362a
void PageFaultHandler::Uninstall()
{
  if (!s_installed)
    return;

  sigaction(SIGSEGV, &s_prev_sigsegv_action, nullptr);
#if defined(__APPLE__) || defined(__aarch64__)
  sigaction(SIGBUS, &s_prev_sigbus_action, nullptr);
.
359a
  s_installed = true;
.
350d
349a
  if (sigaction(SIGBUS, &sa, &s_prev_sigbus_action) != 0)
.
343d
342a
  if (sigaction(SIGSEGV, &sa, &s_prev_sigsegv_action) != 0)
.
327a
#if defined(__APPLE__) || defined(__aarch64__)
  const struct sigaction& prev = (sig == SIGBUS) ? s_prev_sigbus_action : s_prev_sigsegv_action;
#else
  const struct sigaction& prev = s_prev_sigsegv_action;
#endif
  if (prev.sa_flags & SA_SIGINFO)
  {
    if (prev.sa_sigaction)
    {
      prev.sa_sigaction(sig, info, ctx);
      return;
    }
  }
  else if (prev.sa_handler && prev.sa_handler != SIG_DFL && prev.sa_handler != SIG_IGN)
  {
    prev.sa_handler(sig);
    return;
  }

.
271a

static bool s_installed = false;
static struct sigaction s_prev_sigsegv_action;
#if defined(__APPLE__) || defined(__aarch64__)
static struct sigaction s_prev_sigbus_action;
#endif
.
268d
267a
void PageFaultHandler::Uninstall()
{
  if (!s_veh_handle)
    return;

  RemoveVectoredExceptionHandler(s_veh_handle);
  s_veh_handle = nullptr;
}

#elif defined(__SWITCH__)

#include <switch.h>

struct ExceptionFrameA64
{
  u64 x[9];
  u64 lr, sp, pc;
  u32 pstate, afsr0, afsr1, esr;
  u64 far;
};
static_assert(sizeof(ExceptionFrameA64) == 0x78, "ExceptionFrameA64 size mismatch");

namespace PageFaultHandler {
static std::recursive_mutex s_exception_handler_mutex;
static bool s_in_exception_handler = false;
static bool s_installed = false;
} // namespace PageFaultHandler

extern "C" {
alignas(16) u8 switch_exception_stack_top[0x8000];
}

extern "C" void switch_exception_handler(Result reason, ExceptionFrameA64* frame, u64 fp)
{
  const u32 ec = (frame->esr >> 26) & 0x3F;
  const bool is_insn_abort = (ec == 0x20 || ec == 0x21);
  const bool is_data_abort = (ec == 0x24 || ec == 0x25);

  if (!is_data_abort && !is_insn_abort)
  {
    return;
  }

  if (is_insn_abort)
    goto backtrace_and_break;

  {
    std::unique_lock lock(PageFaultHandler::s_exception_handler_mutex);
    if (PageFaultHandler::s_in_exception_handler)
      goto unhandled;

    PageFaultHandler::s_in_exception_handler = true;

    void* const exception_pc = reinterpret_cast<void*>(frame->pc);
    void* const exception_address = reinterpret_cast<void*>(frame->far);
    const bool is_write = IsStoreInstruction(exception_pc);

    const PageFaultHandler::HandlerResult handled =
      PageFaultHandler::HandlePageFault(exception_pc, exception_address, is_write);

    PageFaultHandler::s_in_exception_handler = false;

    if (handled == PageFaultHandler::HandlerResult::ContinueExecution)
      return;
  }

unhandled:

backtrace_and_break:
  {
    char dbg[256];
    int len = std::snprintf(dbg, sizeof(dbg),
                            "[GS] Unhandled fault: PC=%p FAR=%p ESR=%08x EC=%02x LR=%p SP=%p\n",
                            reinterpret_cast<void*>(frame->pc),
                            reinterpret_cast<void*>(frame->far),
                            frame->esr,
                            ec,
                            reinterpret_cast<void*>(frame->lr),
                            reinterpret_cast<void*>(frame->sp));
    svcOutputDebugString(dbg, len);

    u64 cur = fp;
    int depth = 0;
    while (cur && depth < 16 && (cur & 0xF) == 0) {
      u64 prev_fp = 0, lr = 0;
      __builtin_memcpy(&prev_fp, reinterpret_cast<const void*>(cur), 8);
      __builtin_memcpy(&lr, reinterpret_cast<const void*>(cur + 8), 8);

      len = std::snprintf(dbg, sizeof(dbg),
                          "[GS] BT[%d] fp=%016lx lr=%016lx\n", depth, cur, lr);
      svcOutputDebugString(dbg, len);

      if (prev_fp == 0 || prev_fp <= cur)
        break;
      cur = prev_fp;
      depth++;
    }
  }
  svcBreak(BreakReason_Panic, 0, 0);
}

//
__asm__(
    ".text\n"
    ".global __libnx_exception_entry\n"
    ".type __libnx_exception_entry, %function\n"
    "__libnx_exception_entry:\n"
    "    adrp x2, switch_exception_stack_top\n"
    "    add x2, x2, #:lo12:switch_exception_stack_top\n"
    "    add sp, x2, #0x8000\n"
    "\n"
    "    sub sp, sp, #16*37\n"
    "\n"
    "    stp x9, x10, [sp]\n"
    "    stp x11, x12, [sp, #16*1]\n"
    "    stp x13, x14, [sp, #16*2]\n"
    "    stp x15, x16, [sp, #16*3]\n"
    "    stp x17, x18, [sp, #16*4]\n"
    "\n"
    "    stp q0, q1, [sp, #16*5]\n"
    "    stp q2, q3, [sp, #16*7]\n"
    "    stp q4, q5, [sp, #16*9]\n"
    "    stp q6, q7, [sp, #16*11]\n"
    "    stp q8, q9, [sp, #16*13]\n"
    "    stp q10, q11, [sp, #16*15]\n"
    "    stp q12, q13, [sp, #16*17]\n"
    "    stp q14, q15, [sp, #16*19]\n"
    "    stp q16, q17, [sp, #16*21]\n"
    "    stp q18, q19, [sp, #16*23]\n"
    "    stp q20, q21, [sp, #16*25]\n"
    "    stp q22, q23, [sp, #16*27]\n"
    "    stp q24, q25, [sp, #16*29]\n"
    "    stp q26, q27, [sp, #16*31]\n"
    "    stp q28, q29, [sp, #16*33]\n"
    "    stp q30, q31, [sp, #16*35]\n"
    "\n"
    "    mov x2, x29\n"
    "    bl switch_exception_handler\n"
    "\n"
    "    ldp q0, q1, [sp, #16*5]\n"
    "    ldp q2, q3, [sp, #16*7]\n"
    "    ldp q4, q5, [sp, #16*9]\n"
    "    ldp q6, q7, [sp, #16*11]\n"
    "    ldp q8, q9, [sp, #16*13]\n"
    "    ldp q10, q11, [sp, #16*15]\n"
    "    ldp q12, q13, [sp, #16*17]\n"
    "    ldp q14, q15, [sp, #16*19]\n"
    "    ldp q16, q17, [sp, #16*21]\n"
    "    ldp q18, q19, [sp, #16*23]\n"
    "    ldp q20, q21, [sp, #16*25]\n"
    "    ldp q22, q23, [sp, #16*27]\n"
    "    ldp q24, q25, [sp, #16*29]\n"
    "    ldp q26, q27, [sp, #16*31]\n"
    "    ldp q28, q29, [sp, #16*33]\n"
    "    ldp q30, q31, [sp, #16*35]\n"
    "\n"
    "    ldp x9, x10, [sp]\n"
    "    ldp x11, x12, [sp, #16*1]\n"
    "    ldp x13, x14, [sp, #16*2]\n"
    "    ldp x15, x16, [sp, #16*3]\n"
    "    ldp x17, x18, [sp, #16*4]\n"
    "\n"
    "    mov x0, 0\n"
    "    b svcReturnFromException\n"
);

bool PageFaultHandler::Install(Error* error)
{
  s_installed = true;
  return true;
}

void PageFaultHandler::Uninstall()
{
  s_installed = false;
}

#elif (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
258,259d
257a
  s_veh_handle = AddVectoredExceptionHandler(1, ExceptionHandler);
  if (!s_veh_handle)
.
232a

static PVOID s_veh_handle = nullptr;
.
70d
69a
#if defined(__linux__) && (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
22d
21a
#elif !defined(__SWITCH__)
.
15d
14a
#elif defined(__linux__) && (!defined(__ANDROID__) || defined(__LIBRETRO__))
.
wq
PATCHEND
# Modify: src/util/page_fault_handler.cpp (FreeBSD)
ed -s 'src/util/page_fault_handler.cpp' <<'PATCHEND'
?^#error Unsupported platform\.?-2i
#elifdef __FreeBSD__

#ifdef CPU_ARCH_X64
  void* const exception_address = reinterpret_cast<void*>(info->si_addr);
  void* const exception_pc = reinterpret_cast<void*>(static_cast<ucontext_t*>(ctx)->uc_mcontext.mc_rip);
  const bool is_write = (static_cast<ucontext_t*>(ctx)->uc_mcontext.mc_err & 2) != 0;
#else
#error Unsupported architecture.
#endif

.
/^#elif !defined(__SWITCH__)$/i
#elif defined(__FreeBSD__)
#include <signal.h>
#include <ucontext.h>
#include <unistd.h>
.
wq
PATCHEND
# Modify: src/util/page_fault_handler.h
ed -s 'src/util/page_fault_handler.h' <<'PATCHEND'
17a
void Uninstall();

.
wq
PATCHEND
# Modify: src/util/postprocessing.h
ed -s 'src/util/postprocessing.h' <<'PATCHEND'
190a
#endif // !__LIBRETRO__
.
4a

#ifdef __LIBRETRO__
#include "postprocessing_libretro.h"
#else
.
wq
PATCHEND
mkdir -p 'src/util'
# Add: src/util/postprocessing_libretro.h
cat > 'src/util/postprocessing_libretro.h' <<'PATCHEND'
#pragma once

#include "common/types.h"

class SettingsInterface;
class GPUTexture;

namespace PostProcessing {

namespace Config {
inline constexpr const char* DISPLAY_CHAIN_SECTION_NAME = "PostProcessing";
inline constexpr const char* INTERNAL_CHAIN_SECTION_NAME = "InternalPostProcessing";

inline u32 GetStageCount(const SettingsInterface&, const char*) { return 0; }
inline bool IsEnabled(const SettingsInterface&, const char*) { return false; }
inline void ClearStages(SettingsInterface&, const char*) {}
} // namespace Config

class Chain
{
public:
  Chain(const char*) {}
  bool IsActive() const { return false; }
  bool NeedsDepthBuffer() const { return false; }
  bool CheckTargets(u32, u32, u8, u32, u32, u32, u32) { return false; }
  GPUTexture* GetOutputTexture() { return nullptr; }
  void Apply(GPUTexture*, GPUTexture*, GPUTexture*, const class GSVector4i&, u32, u32, u32, u32) {}
  void LoadStages(auto&, const SettingsInterface&, bool) {}
  void UpdateSettings(auto&, const SettingsInterface&) {}
};

} // namespace PostProcessing
PATCHEND
mkdir -p 'src/util'
# Add: src/util/shaderc_compat.h
cat > 'src/util/shaderc_compat.h' <<'PATCHEND'
#pragma once

#include "shaderc/shaderc.h"

#ifdef __cplusplus
extern "C" {
#endif

SHADERC_EXPORT const char* shaderc_compilation_status_to_string(
    shaderc_compilation_status status);

SHADERC_EXPORT void shaderc_compile_options_set_generate_nonsemantic_debug_info(shaderc_compile_options_t options);
SHADERC_EXPORT void shaderc_compile_options_set_generate_nonsemantic_debug_source(shaderc_compile_options_t options);

SHADERC_EXPORT shaderc_compilation_result_t shaderc_optimize_spv(
    const shaderc_compiler_t compiler, const void* spirv, size_t spirv_size,
    const shaderc_compile_options_t additional_options);

#ifdef __cplusplus
}
#endif
PATCHEND
# Modify: src/util/shadergen.cpp
ed -s 'src/util/shadergen.cpp' <<'PATCHEND'
832d
831a
  ss << "  #if API_OPENGL || API_OPENGL_ES || API_VULKAN || API_DEKO3D\n";
.
242a
  DefineMacro(ss, "API_DEKO3D", m_render_api == RenderAPI::Deko3D);
.
229a

    if (!GLAD_GL_VERSION_4_0 && GLAD_GL_ARB_sample_shading)
      ss << "#extension GL_ARB_sample_shading : enable\n";
    if (!GLAD_GL_VERSION_4_0 && GLAD_GL_ARB_gpu_shader5)
      ss << "#extension GL_ARB_gpu_shader5 : enable\n";
.
177a
#ifdef __SWITCH__
  if (m_render_api == RenderAPI::Deko3D)
    ss << "#version 460\n\n"; // RSDuck-tested; UAM mesa frontend rejects "450 core" suffix
  else
#endif
.
68a

#ifdef __SWITCH__
    case RenderAPI::Deko3D:
      return GPUShaderLanguage::GLSL;
#endif
.
41a
#ifdef __SWITCH__
      if (m_render_api == RenderAPI::Deko3D)
      {
        m_use_glsl_interface_blocks = true;
        m_use_glsl_binding_layout = true;
      }
#endif
.
wq
PATCHEND
# Modify: src/util/vulkan_device.cpp
ed -s 'src/util/vulkan_device.cpp' <<'PATCHEND'
1888s/^/  /
1889a
    m_external_device = false;
.
1887a
    if (!m_external_device)
.
1842a
bool VulkanDevice::CreateDeviceFromExternal(VkPhysicalDevice physical_device, VkDevice device, VkQueue graphics_queue,
                                            u32 graphics_queue_family_index, CreateFlags create_flags, Error* error)
{
  m_physical_device = physical_device;
  m_device = device;
  m_graphics_queue = graphics_queue;
  m_graphics_queue_family_index = graphics_queue_family_index;
  m_present_queue = VK_NULL_HANDLE;
  m_present_queue_family_index = 0;
  m_external_device = true;

  if (!VulkanLoader::LoadDeviceFunctions(device, error))
    return false;

  vkGetPhysicalDeviceProperties(physical_device, &m_device_properties);
  m_device_driver_properties = {};

  // Query device properties2 for driver info if available.
  if (vkGetPhysicalDeviceProperties2)
  {
    m_device_driver_properties.sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES;
    VkPhysicalDeviceProperties2 properties2 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, nullptr};
    properties2.pNext = &m_device_driver_properties;
    vkGetPhysicalDeviceProperties2(physical_device, &properties2);
  }

  // Enumerate available extensions and set feature flags.
  u32 extension_count = 0;
  VkResult res = vkEnumerateDeviceExtensionProperties(physical_device, nullptr, &extension_count, nullptr);
  if (res != VK_SUCCESS || extension_count == 0)
  {
    Error::SetStringView(error, "Failed to enumerate device extensions.");
    return false;
  }

  // Set driver type for external device
  SetDriverType(VulkanLoader::GuessDriverType(m_device_properties, m_device_driver_properties));

  DynamicHeapArray<VkExtensionProperties> available_extensions(extension_count);
  vkEnumerateDeviceExtensionProperties(physical_device, nullptr, &extension_count, available_extensions.data());

  // Check which optional extensions are available (don't enable — device already created).
  VkPhysicalDeviceFeatures enabled_features = {};
  ExtensionList dummy_extensions;
  EnableOptionalDeviceExtensions(physical_device, available_extensions.cspan(), dummy_extensions, enabled_features,
                                 false, nullptr);

  // These need their feature bit enabled at device creation, which the frontend owns, so we can't rely on them.
  m_optional_extensions.vk_khr_timeline_semaphore = false;
  m_optional_extensions.vk_ext_pipeline_creation_cache_control = false;

  SetFeatures(create_flags, physical_device, enabled_features);

  // Apply Adreno-specific workarounds for external device (MUST be after SetFeatures to stick)
// Disable feedback loops and dual-source blend on Adreno to match OpenGL path which never uses these features
// (OpenGL always falls back to simpler blending that works correctly)
if (m_driver_type == GPUDriverType::QualcommProprietary || m_driver_type == GPUDriverType::ARMProprietary)
{
  create_flags |= CreateFlags::DisableFeedbackLoops | CreateFlags::DisableFramebufferFetch | CreateFlags::DisableDualSourceBlend;
  m_features.feedback_loops = false;
  m_features.framebuffer_fetch = false;
  m_features.dual_source_blend = false;
}

  if (!CreateAllocator() || !CreatePersistentDescriptorPool() || !CreateCommandBuffers() || !CreatePipelineLayouts())
    return false;

  if (!CreateNullTexture(error))
    return false;

  if (!CreateBuffers() || !CreatePersistentDescriptorSets())
  {
    Error::SetStringView(error, "Failed to create buffers/descriptor sets");
    return false;
  }

  INFO_LOG("Created VulkanDevice from external handles (GPU: {})", m_device_properties.deviceName);
  return true;
}

void VulkanDevice::SetExternalDeviceHandles(VkPhysicalDevice physical_device, VkDevice device,
                                             VkQueue graphics_queue, u32 graphics_queue_family_index)
{
  m_pending_external_physical_device = physical_device;
  m_pending_external_device = device;
  m_pending_external_queue = graphics_queue;
  m_pending_external_queue_family = graphics_queue_family_index;
}

void VulkanDevice::SetQueueLockCallbacks(QueueCallback lock, QueueCallback unlock)
{
  m_queue_lock_callback = std::move(lock);
  m_queue_unlock_callback = std::move(unlock);
}

.
1747a
  // If external device handles were pre-set (libretro Vulkan), use them instead of creating our own.
  if (m_pending_external_device != VK_NULL_HANDLE)
  {
    INFO_LOG("Using pre-set external Vulkan device handles");
    const bool result = CreateDeviceFromExternal(m_pending_external_physical_device, m_pending_external_device,
                                                 m_pending_external_queue, m_pending_external_queue_family,
                                                 create_flags, error);
    m_pending_external_physical_device = VK_NULL_HANDLE;
    m_pending_external_device = VK_NULL_HANDLE;
    m_pending_external_queue = VK_NULL_HANDLE;
    m_pending_external_queue_family = 0;
    return result;
  }

.
1548a
}

void VulkanDevice::DeferSemaphoreDestruction(VkSemaphore object)
{
  m_cleanup_objects.emplace_back(GetCurrentFenceCounter(),
                                 [this, object]() { vkDestroySemaphore(m_device, object, nullptr); });
.
1515a
void VulkanDevice::SubmitCommandBufferAndSignal(VkSemaphore signal_semaphore)
{
  if (InRenderPass())
    EndRenderPass();

  EndAndSubmitCommandBuffer(false, nullptr, false, signal_semaphore);

  InvalidateCachedState();
}

.
1361a

  if (m_queue_unlock_callback)
    m_queue_unlock_callback();
.
1340a
  else if (signal_semaphore != VK_NULL_HANDLE)
  {
    signal_semaphores[submit_info.signalSemaphoreCount++] = signal_semaphore;
  }

  if (m_queue_lock_callback)
    m_queue_lock_callback();
.
1271d
1270a
                                             bool explicit_present, VkSemaphore signal_semaphore)
.
359d
358a
#if defined(_WIN32) || defined(__ANDROID__)
.
wq
PATCHEND
# Modify: src/util/vulkan_device.h
ed -s 'src/util/vulkan_device.h' <<'PATCHEND'
387a
  bool m_external_device = false;

  VkPhysicalDevice m_pending_external_physical_device = VK_NULL_HANDLE;
  VkDevice m_pending_external_device = VK_NULL_HANDLE;
  VkQueue m_pending_external_queue = VK_NULL_HANDLE;
  u32 m_pending_external_queue_family = 0;

  QueueCallback m_queue_lock_callback;
  QueueCallback m_queue_unlock_callback;
.
379d
378a
  void EndAndSubmitCommandBuffer(bool wait_for_completion, VulkanSwapChain* present_swap_chain, bool explicit_present,
                                 VkSemaphore signal_semaphore = VK_NULL_HANDLE);
.
242a

  bool CreateDeviceFromExternal(VkPhysicalDevice physical_device, VkDevice device, VkQueue graphics_queue,
                                u32 graphics_queue_family_index, CreateFlags create_flags, Error* error);

  void SetExternalDeviceHandles(VkPhysicalDevice physical_device, VkDevice device, VkQueue graphics_queue,
                                u32 graphics_queue_family_index);

  using QueueCallback = std::function<void()>;
  void SetQueueLockCallbacks(QueueCallback lock, QueueCallback unlock);
.
239a
  void SubmitCommandBufferAndSignal(VkSemaphore signal_semaphore);

.
218a
  void DeferSemaphoreDestruction(VkSemaphore object);
.
wq
PATCHEND
# Modify: src/util/vulkan_loader.cpp
ed -s 'src/util/vulkan_loader.cpp' <<'PATCHEND'
530a
}

bool VulkanLoader::AdoptExternalInstance(VkInstance instance, PFN_vkGetInstanceProcAddr get_instance_proc_addr,
                                         Error* error)
{
  const std::lock_guard lock(s_locals.mutex);

  // If we already have an instance, release it first.
  if (s_locals.instance != VK_NULL_HANDLE)
    LockedDestroyVulkanInstance();

  // Use the provided proc addr to bootstrap function loading.
  vkGetInstanceProcAddr = get_instance_proc_addr;

  if (!LoadInstanceFunctions(instance, error))
  {
    DynamicLibrary::ClearSymbols(s_vulkan_instance_entry_points);
    return false;
  }

  s_locals.instance = instance;
  s_locals.reference_count = 1;
  s_locals.is_external_instance = true;
  s_locals.is_debug_instance = false;
  s_locals.is_gpu_validation_instance = false;
  s_locals.window_type = WindowInfoType::Surfaceless;
  s_locals.optional_extensions = {};

  INFO_LOG("Adopted external Vulkan instance {:p}", static_cast<void*>(instance));
  return true;
.
502a
  s_locals.is_external_instance = false;
.
498a
  }
.
497a
  {
.
496a
  }
.
495d
494a
  if (s_locals.is_external_instance)
  {
    // External instance is owned by the frontend (e.g., libretro) — do not destroy.
    DEV_LOG("Releasing external Vulkan instance (not destroying).");
  }
  else if (vkDestroyInstance)
  {
.
67a
  bool is_external_instance = false;
.
wq
PATCHEND
# Modify: src/util/vulkan_loader.h
ed -s 'src/util/vulkan_loader.h' <<'PATCHEND'
36a
bool AdoptExternalInstance(VkInstance instance, PFN_vkGetInstanceProcAddr get_instance_proc_addr, Error* error);

.
wq
PATCHEND
# Modify: src/util/xinput_source.h
ed -s 'src/util/xinput_source.h' <<'PATCHEND'
7s/X/x/
wq
PATCHEND
