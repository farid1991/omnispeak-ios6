#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Omnispeak (Commander Keen 4-6) -> 32-bit iOS 6.0 Port & Theos Build Script
# Target Architectures : armv7 armv7s
# iPhoneOS SDK         : iPhoneOS6.1.sdk
# Package Output       : BOTH
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
SDK_VER="6.1"
MIN_IOS="6.0"
ARCHS=(armv7 armv7s)
APP_NAME="Omnispeak"
REPO_URL="${REPO_URL:-https://github.com/sulix/omnispeak.git}"
PIN_FILE="$ROOT_DIR/omnispeak.pin"   # upstream commit used for builds (create it with: ./port_omnispeak_ios6.sh pin)
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"

log() { printf "[omnispeak-ios6] %s\n" "$1"; }
die() { printf "[omnispeak-ios6] ERROR: %s\n" "$1" >&2; exit 1; }

# ------------------------------------------------------------------------------
# Commands:  (none) build | pin | clean | distclean | help
#   pin        save the current omnispeak/ checkout commit into omnispeak.pin (commit that file)
#   clean      remove build output and generated files, keep the upstream clone and SDL download
#   distclean  clean + remove the upstream clone, SDL sources/objects and the cross-built SDL
# ./data, ./ios6_port, the Makefile and other source files are never touched.
# ------------------------------------------------------------------------------
pin_upstream() {
    [ -d "$ROOT_DIR/omnispeak/.git" ] || die "No omnispeak/ checkout to pin. Run a build first."
    local sha
    sha="$(git -C "$ROOT_DIR/omnispeak" rev-parse HEAD)"
    printf '%s\n' "$sha" > "$PIN_FILE"
    log "Pinned upstream $REPO_URL at $sha"
    log "Saved to omnispeak.pin - commit this file so every build uses the same upstream."
}

clean_generated() {
    log "Removing build output and generated files..."
    rm -rf "$ROOT_DIR/.theos" "$ROOT_DIR/obj" "$ROOT_DIR/packages" \
           "$ROOT_DIR/layout/DEBIAN" "$ROOT_DIR/omnispeak_sources.mk"
    rmdir "$ROOT_DIR/layout" 2>/dev/null || true
    rm -f "$ROOT_DIR"/Resources/Icon*.png "$ROOT_DIR"/Resources/Default*.png
}

clean_upstream() {
    log "Removing upstream clone, SDL sources and the cross-built SDL..."
    rm -rf "$ROOT_DIR/omnispeak" "$ROOT_DIR/.build_sdl2" "$ROOT_DIR/libs" "$ROOT_DIR/sdl2-ios6"
}

case "${1:-build}" in
    build) ;;
    pin) pin_upstream; exit 0 ;;
    clean) clean_generated; log "Done."; exit 0 ;;
    distclean) clean_generated; clean_upstream; log "Done. ./data and the source files were left alone."; exit 0 ;;
    -h|--help|help)
        printf 'Usage: %s [build|pin|clean|distclean]\n' "$0"
        printf '  build      (default) build the .deb and .ipa\n'
        printf '  pin        save the current upstream commit to omnispeak.pin\n'
        printf '  clean      remove build output and generated files\n'
        printf '  distclean  clean + remove the upstream clone, SDL sources and cross-built SDL\n'
        exit 0 ;;
    *) die "Unknown command '$1' (use build, pin, clean or distclean)" ;;
esac

# 1. Verify Theos, iOS 6 SDK, and resolve Theos cross-compilation toolchain
: "${THEOS:?Set THEOS environment variable (e.g. export THEOS=~/theos)}"
SDK_PATH="$THEOS/sdks/iPhoneOS${SDK_VER}.sdk"
[ -d "$SDK_PATH" ] || die "Missing iOS ${SDK_VER} SDK at $SDK_PATH"

HOST_OS="$(uname -s | tr '[:upper:]' '[:lower:]')"
HOST_ARCH="$(uname -m)"
TOOLCHAIN_BIN=""
for CANDIDATE in \
    "$THEOS/toolchain/$HOST_OS/iphone/bin" \
    "$THEOS/toolchain/$HOST_OS/$HOST_ARCH/iphone/bin" \
    "$THEOS/toolchain/linux/iphone/bin" \
    "$THEOS/toolchain/darwin/iphone/bin"; do
    if [ -d "$CANDIDATE" ]; then
        TOOLCHAIN_BIN="$CANDIDATE"
        break
    fi
done

if [ -n "$TOOLCHAIN_BIN" ]; then
    export PATH="$TOOLCHAIN_BIN:$THEOS/bin:$PATH"
fi

# Theos converts Info.plist with the first "plistutil" on PATH. The copy bundled in some Theos toolchains
# (notably on arm64 hosts) needs a libplist that may not be installed
# ("error while loading shared libraries: libplist-2.0.so.4"), which stops "make package" with Error 127.
# If that happens, fall back to a working system copy.
plistutil_loads() {   # $1 = plistutil binary; succeeds unless the dynamic loader fails
    local out
    out="$("$1" --help 2>&1 || true)"
    ! printf '%s' "$out" | grep -qi "error while loading shared libraries"
}
if command -v plistutil >/dev/null 2>&1 && ! plistutil_loads "$(command -v plistutil)"; then
    BROKEN_PLISTUTIL="$(command -v plistutil)"
    PLIST_SHIM="$ROOT_DIR/.build_sdl2/plist-shim"
    FOUND_PLISTUTIL=""
    for candidate in /usr/bin/plistutil /usr/local/bin/plistutil; do
        if [ -x "$candidate" ] && [ "$candidate" != "$BROKEN_PLISTUTIL" ] && plistutil_loads "$candidate"; then
            FOUND_PLISTUTIL="$candidate"
            break
        fi
    done
    if [ -z "$FOUND_PLISTUTIL" ]; then
        die "plistutil ($BROKEN_PLISTUTIL) cannot load its libraries and no working system copy was found. Install one with: sudo apt install libplist-utils"
    fi
    mkdir -p "$PLIST_SHIM"
    ln -sf "$FOUND_PLISTUTIL" "$PLIST_SHIM/plistutil"
    export PATH="$PLIST_SHIM:$PATH"
    log "plistutil at $BROKEN_PLISTUTIL cannot load its libraries; using $FOUND_PLISTUTIL instead."
fi

pick_tool() {
    for name in "$@"; do
        if [ -n "$TOOLCHAIN_BIN" ] && [ -x "$TOOLCHAIN_BIN/$name" ]; then
            echo "$TOOLCHAIN_BIN/$name"
            return 0
        fi
        if command -v "$name" >/dev/null 2>&1; then
            command -v "$name"
            return 0
        fi
    done
    return 1
}

CC_BIN="$(pick_tool arm-apple-darwin11-clang clang)" || die "clang not found in Theos toolchain ($TOOLCHAIN_BIN)"
AR_BIN="$(pick_tool arm-apple-darwin11-ar llvm-ar ar)" || die "ar not found in Theos toolchain ($TOOLCHAIN_BIN)"
RANLIB_BIN="$(pick_tool arm-apple-darwin11-ranlib llvm-ranlib ranlib)" || true
LIPO_BIN="$(pick_tool arm-apple-darwin11-lipo llvm-lipo lipo)" || die "lipo not found in Theos toolchain ($TOOLCHAIN_BIN)"
LDID_BIN="$(pick_tool ldid)" || true

log "Using THEOS=$THEOS"
log "Using SDK=$SDK_PATH"
log "Using Toolchain=${TOOLCHAIN_BIN:-system PATH}"
log "Using CC=$CC_BIN"

# Preflight smoke check: verify Theos clang + ld64 can compile & link for 32-bit iOS 6
SMOKE_TEST_BIN="$(mktemp /tmp/omnispeak_ios6_smoke.XXXXXX)"
trap 'rm -f "$SMOKE_TEST_BIN"' EXIT

LD_FLAG=""
if [ -n "$TOOLCHAIN_BIN" ]; then
    if [ -x "$TOOLCHAIN_BIN/ld" ]; then
        LD_FLAG="-B $TOOLCHAIN_BIN"
    elif [ -x "$TOOLCHAIN_BIN/ld64" ]; then
        LD_FLAG="-B $TOOLCHAIN_BIN -fuse-ld=$TOOLCHAIN_BIN/ld64"
    elif [ -x "$TOOLCHAIN_BIN/arm-apple-darwin11-ld" ]; then
        LD_FLAG="-B $TOOLCHAIN_BIN -fuse-ld=$TOOLCHAIN_BIN/arm-apple-darwin11-ld"
    fi
fi

arch_flags_for() {
    local a="$1"
    if [ "$HOST_OS" = "darwin" ]; then
        echo "-arch $a -miphoneos-version-min=$MIN_IOS"
    else
        echo "-target ${a}-apple-ios${MIN_IOS} -miphoneos-version-min=$MIN_IOS"
    fi
}

if ! printf 'int main(void){return 0;}\n' | "$CC_BIN" $LD_FLAG $(arch_flags_for "${ARCHS[0]}") -isysroot "$SDK_PATH" -x c - -o "$SMOKE_TEST_BIN"; then
    die "Theos toolchain smoke link failed for ${ARCHS[0]} against $SDK_PATH. Verify $THEOS/toolchain/$HOST_OS/iphone/bin has clang and ld/ld64."
fi

# 2. Fetch sulix/omnispeak upstream repository (at the commit saved in omnispeak.pin, if present)
PIN_REF="${OMNISPEAK_REF:-}"
if [ -z "$PIN_REF" ] && [ -f "$PIN_FILE" ]; then
    PIN_REF="$(tr -d ' \t\r\n' < "$PIN_FILE")"
fi
IS_SHA=0
if printf '%s' "$PIN_REF" | grep -qE '^[0-9a-f]{40}$'; then IS_SHA=1; fi

if [ ! -d "$ROOT_DIR/omnispeak/.git" ]; then
    if [ -n "$PIN_REF" ]; then
        log "Fetching $REPO_URL at pinned ref $PIN_REF..."
        mkdir -p "$ROOT_DIR/omnispeak"
        git -C "$ROOT_DIR/omnispeak" init -q
        git -C "$ROOT_DIR/omnispeak" remote add origin "$REPO_URL"
        if ! git -C "$ROOT_DIR/omnispeak" fetch -q --depth 1 origin "$PIN_REF"; then
            log "Shallow fetch of the pinned ref failed, fetching full history..."
            git -C "$ROOT_DIR/omnispeak" fetch -q origin "$PIN_REF" || git -C "$ROOT_DIR/omnispeak" fetch -q origin
        fi
        git -C "$ROOT_DIR/omnispeak" checkout -q "$PIN_REF" 2>/dev/null || git -C "$ROOT_DIR/omnispeak" checkout -q FETCH_HEAD
    else
        log "Cloning $REPO_URL (not pinned: run './port_omnispeak_ios6.sh pin' once the build works)..."
        git clone --depth 1 "$REPO_URL" "$ROOT_DIR/omnispeak"
    fi
else
    CURRENT_SHA="$(git -C "$ROOT_DIR/omnispeak" rev-parse HEAD 2>/dev/null || true)"
    if [ "$IS_SHA" = 1 ] && [ "$CURRENT_SHA" != "$PIN_REF" ]; then
        die "omnispeak/ is at $CURRENT_SHA but omnispeak.pin says $PIN_REF. Run './port_omnispeak_ios6.sh distclean' and build again, or run 'pin' to accept the current checkout."
    fi
    log "Using existing omnispeak checkout at ${CURRENT_SHA:-unknown}."
fi

# 2b. Game data is provided by the user in ./data (it is packaged into the .deb under
#     /var/mobile/Documents/Omnispeak). Nothing is taken from omnispeak/data automatically.
if [ ! -d "$ROOT_DIR/data" ]; then
    log "No ./data folder: creating an empty one. The package will then contain no game data; copy it to the device later (see README)."
    mkdir -p "$ROOT_DIR/data"
fi

# 3. Cross-compile SDL 2.0.3 static library using Theos toolchain (last SDL2 with native iOS 6 SDK support)
mkdir -p "$ROOT_DIR/libs" "$ROOT_DIR/sdl2-ios6/include"
# SDL 2.0.3's SDL_setenv() passes a NULL value straight to libc setenv(), which crashes
# (Omnispeak calls SDL_setenv("SDL_AUDIODRIVER", NULL, ...) in SD_SDL_Startup). We patch SDL's
# source with a NULL guard; rebuild a libSDL2.a that was built before that patch existed.
SDL_PATCH_STAMP="$ROOT_DIR/libs/.sdl2-setenv-guard"
if [ -f "$ROOT_DIR/libs/libSDL2.a" ] && [ ! -f "$SDL_PATCH_STAMP" ]; then
    log "Existing libSDL2.a predates the SDL_setenv NULL guard; rebuilding SDL..."
    rm -f "$ROOT_DIR/libs/libSDL2.a"
fi

if [ ! -f "$ROOT_DIR/libs/libSDL2.a" ]; then
    SDL2_VER="2.0.3"
    SDL2_DIR="$ROOT_DIR/.build_sdl2/SDL2-${SDL2_VER}"
    mkdir -p "$ROOT_DIR/.build_sdl2"
    if [ ! -d "$SDL2_DIR" ]; then
        log "Downloading SDL2 ${SDL2_VER} (native iPhoneOS6.x SDK UIKit + OpenGLES1/2 support)..."
        curl -fL "https://www.libsdl.org/release/SDL2-${SDL2_VER}.tar.gz" -o "$ROOT_DIR/.build_sdl2/SDL2.tar.gz"
        tar -xzf "$ROOT_DIR/.build_sdl2/SDL2.tar.gz" -C "$ROOT_DIR/.build_sdl2"
    fi

    SDL_GETENV_C="$SDL2_DIR/src/stdlib/SDL_getenv.c"
    [ -f "$SDL_GETENV_C" ] || die "Missing $SDL_GETENV_C"
    if ! grep -q "ios6-port: NULL guard" "$SDL_GETENV_C"; then
        log "Patching SDL_setenv() to reject a NULL value..."
        perl -0pi -e 's/(\bSDL_setenv\s*\(\s*const\s+char\s*\*\s*name\s*,\s*const\s+char\s*\*\s*value\s*,\s*int\s+overwrite\s*\)\s*\{)/$1\n    \/* ios6-port: NULL guard (libc setenv() crashes on a NULL value) *\/\n    if (!name || !value) {\n        return (-1);\n    }\n/g' "$SDL_GETENV_C"
        grep -q "ios6-port: NULL guard" "$SDL_GETENV_C" || die "Could not patch SDL_setenv() in $SDL_GETENV_C"
    fi

    cp -R "$SDL2_DIR/include/"* "$ROOT_DIR/sdl2-ios6/include/"
    THIN_LIBS=()

    # Exact iOS UIKit / CoreAudio / OpenGLES1+2 SDL2 source directories (skipping SDL_uikit_main.c)
    SDL2_SRC_DIRS=(
        "$SDL2_DIR/src"
        "$SDL2_DIR/src/atomic"
        "$SDL2_DIR/src/audio"
        "$SDL2_DIR/src/audio/coreaudio"
        "$SDL2_DIR/src/audio/dummy"
        "$SDL2_DIR/src/cpuinfo"
        "$SDL2_DIR/src/events"
        "$SDL2_DIR/src/file"
        "$SDL2_DIR/src/file/cocoa"
        "$SDL2_DIR/src/filesystem/cocoa"
        "$SDL2_DIR/src/haptic"
        "$SDL2_DIR/src/haptic/dummy"
        "$SDL2_DIR/src/joystick"
        "$SDL2_DIR/src/joystick/iphoneos"
        "$SDL2_DIR/src/loadso/dlopen"
        "$SDL2_DIR/src/power"
        "$SDL2_DIR/src/power/uikit"
        "$SDL2_DIR/src/render"
        "$SDL2_DIR/src/render/opengles"
        "$SDL2_DIR/src/render/opengles2"
        "$SDL2_DIR/src/render/software"
        "$SDL2_DIR/src/stdlib"
        "$SDL2_DIR/src/thread"
        "$SDL2_DIR/src/thread/pthread"
        "$SDL2_DIR/src/timer"
        "$SDL2_DIR/src/timer/unix"
        "$SDL2_DIR/src/video"
        "$SDL2_DIR/src/video/uikit"
        "$SDL2_DIR/src/video/dummy"
    )

    SDL2_SRCS=()
    for SDIR in "${SDL2_SRC_DIRS[@]}"; do
        [ -d "$SDIR" ] || continue
        while IFS= read -r srcfile; do
            SDL2_SRCS+=("$srcfile")
        done < <(find "$SDIR" -maxdepth 1 -type f \( -name '*.c' -o -name '*.m' \) ! -name 'SDL_uikit_main.c' | sort)
    done

    for ARCH in "${ARCHS[@]}"; do
        log "Cross-compiling libSDL2.a for $ARCH (iOS $MIN_IOS) via Theos toolchain..."
        OBJ_DIR="$ROOT_DIR/.build_sdl2/obj-$ARCH"
        OUT_LIB="$ROOT_DIR/.build_sdl2/libSDL2-$ARCH.a"
        rm -rf "$OBJ_DIR" "$OUT_LIB"
        mkdir -p "$OBJ_DIR"

        COMMON_FLAGS="$LD_FLAG $(arch_flags_for "$ARCH") -isysroot $SDK_PATH -O2 -fPIC -DTARGET_OS_IPHONE=1 -DSDL_STATIC_LIB=1 -I$SDL2_DIR/include"

        OBJS=()
        idx=0
        for SRC in "${SDL2_SRCS[@]}"; do
            idx=$((idx + 1))
            OBJ="$OBJ_DIR/$(printf '%04d' "$idx")_$(basename "$SRC").o"
            case "$SRC" in
                *.m)
                    "$CC_BIN" $COMMON_FLAGS -fno-objc-arc -c "$SRC" -o "$OBJ"
                    ;;
                *)
                    "$CC_BIN" $COMMON_FLAGS -c "$SRC" -o "$OBJ"
                    ;;
            esac
            OBJS+=("$OBJ")
        done

        "$AR_BIN" rcs "$OUT_LIB" "${OBJS[@]}"
        if [ -n "${RANLIB_BIN:-}" ]; then
            "$RANLIB_BIN" "$OUT_LIB"
        fi
        THIN_LIBS+=("$OUT_LIB")
    done

    log "Creating universal 32-bit libSDL2.a with Theos lipo..."
    "$LIPO_BIN" -create "${THIN_LIBS[@]}" -output "$ROOT_DIR/libs/libSDL2.a"
    touch "$SDL_PATCH_STAMP"
fi

# 4. Inspect Omnispeak upstream Makefile & ck_config.h and patch entry hook
PATCH_MARKER="$ROOT_DIR/omnispeak/.ios6_patched"
if [ ! -f "$PATCH_MARKER" ]; then
    log "Applying non-destructive iOS 6 entry hook to omnispeak/src/ck_main.c..."
    if grep -qE '^[[:space:]]*int[[:space:]]+main\(' "$ROOT_DIR/omnispeak/src/ck_main.c" 2>/dev/null; then
        sed -i.bak 's/^[[:space:]]*int[[:space:]]*main(/int omnispeak_main(/' "$ROOT_DIR/omnispeak/src/ck_main.c"
    fi
    touch "$PATCH_MARKER"
fi

log "Generating omnispeak_sources.mk from upstream omnispeak/src/Makefile & ck_config.h..."
SHIM_BIN="$ROOT_DIR/.build_sdl2/shim_bin"
mkdir -p "$SHIM_BIN"
cat > "$SHIM_BIN/sdl2-config" <<'SHIM_EOF'
#!/usr/bin/env sh
BASE_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
case "${1:-}" in
    --cflags) echo "-I$BASE_DIR/sdl2-ios6/include" ;;
    --libs)   echo "-L$BASE_DIR/libs -lSDL2" ;;
    *)        echo "2.0.3" ;;
esac
SHIM_EOF
chmod +x "$SHIM_BIN/sdl2-config"

# Dry-run upstream Makefile (disabling OpenGL/Vulkan desktop renderers if flags exist)
MAKE_DRY="$(PATH="$SHIM_BIN:$PATH" make -C "$ROOT_DIR/omnispeak/src" -n WITH_SDL2GL=0 WITH_OPENGL=0 WITH_VULKAN=0 2>/dev/null || PATH="$SHIM_BIN:$PATH" make -C "$ROOT_DIR/omnispeak/src" -n 2>/dev/null || true)"

# Extract upstream -D defines (falling back to ck_config.h inspection)
EXTRACTED_DEFS="$(printf '%s\n' "$MAKE_DRY" | grep -oE -- '-D[A-Za-z0-9_]+(=[^[:space:]]+)?' | grep -vE '^-D(WITH_SDL2GL|WITH_OPENGL|WITH_VULKAN|WITH_SDL2VK|WITH_DOS)' | sort -u | tr '\n' ' ' || true)"

# Ensure episode macros referenced in ck_config.h are defined (without duplicate redefinition)
if [ -f "$ROOT_DIR/omnispeak/src/ck_config.h" ]; then
    EP_MACROS="$(grep -B 12 -i "Need to enable at least one episode" "$ROOT_DIR/omnispeak/src/ck_config.h" | grep -oE '[A-Za-z_][A-Za-z0-9_]*(KEEN|EP)[A-Za-z0-9_]*[456][A-Za-z0-9_]*' | sort -u || true)"
    [ -z "$EP_MACROS" ] && EP_MACROS="WITH_KEEN4 WITH_KEEN5 WITH_KEEN6"
    for M in $EP_MACROS; do
        [[ "$EXTRACTED_DEFS" == *"$M"* ]] && continue
        case "all" in
            all)    EXTRACTED_DEFS="$EXTRACTED_DEFS -D$M=1" ;;
            keen4)  [[ "$M" == *4* ]] && EXTRACTED_DEFS="$EXTRACTED_DEFS -D$M=1" ;;
            keen5)  [[ "$M" == *5* ]] && EXTRACTED_DEFS="$EXTRACTED_DEFS -D$M=1" ;;
            keen6)  [[ "$M" == *6* ]] && EXTRACTED_DEFS="$EXTRACTED_DEFS -D$M=1" ;;
        esac
    done
fi

# Extract exact .c and .cpp source files (skipping desktop GL/Vulkan/DOS/SDL1.2 video drivers)
C_LIST=""
CPP_LIST=""
if [ -n "$MAKE_DRY" ]; then
    for rel in $(printf '%s\n' "$MAKE_DRY" | grep -oE '[A-Za-z0-9_./-]+\.c\b' | sort -u); do
        base="$(basename "$rel")"
        case "$base" in
            *_dos.c|*_sdl12.c|*_sdl2vk.c|*_sdl2gl.c|*_gl.c|*_vk.c) continue ;;
        esac
        if [ -f "$ROOT_DIR/omnispeak/src/$rel" ]; then
            C_LIST="$C_LIST omnispeak/src/$rel"
        fi
    done
    for rel in $(printf '%s\n' "$MAKE_DRY" | grep -oE '[A-Za-z0-9_./-]+\.cpp\b' | sort -u); do
        if [ -f "$ROOT_DIR/omnispeak/src/$rel" ]; then
            CPP_LIST="$CPP_LIST omnispeak/src/$rel"
        fi
    done
fi

# Ensure SDL2 software renderer backend (id_vl_sdl2.c) is present if upstream list was extracted
if [ -n "$C_LIST" ] && [ -f "$ROOT_DIR/omnispeak/src/id_vl_sdl2.c" ] && [[ "$C_LIST" != *"id_vl_sdl2.c"* ]]; then
    C_LIST="$C_LIST omnispeak/src/id_vl_sdl2.c"
fi

cat > "$ROOT_DIR/omnispeak_sources.mk" <<MK_EOF
# Auto-generated from omnispeak/src/Makefile & ck_config.h
OMNISPEAK_DEFINES := $EXTRACTED_DEFS
MK_EOF
if [ -n "$C_LIST" ]; then
    printf 'OMNISPEAK_C_SRCS := %s\n' "$C_LIST" >> "$ROOT_DIR/omnispeak_sources.mk"
fi
if [ -n "$CPP_LIST" ]; then
    printf 'OMNISPEAK_CPP_SRCS := %s\n' "$CPP_LIST" >> "$ROOT_DIR/omnispeak_sources.mk"
fi

# 5. Stage Theos DEBIAN postinst, Resources & iOS 6 SpringBoard Icons from ./omnispeak/unixicon.png
mkdir -p "$ROOT_DIR/layout/DEBIAN" "$ROOT_DIR/Resources"
cp "$ROOT_DIR/postinst" "$ROOT_DIR/layout/DEBIAN/postinst"
chmod 0755 "$ROOT_DIR/layout/DEBIAN/postinst"

generate_ios6_icon() {
    local src="$1"
    local dst="$2"
    local sz="$3"

    if command -v magick >/dev/null 2>&1; then
        magick "$src" -filter Point -resize "${sz}x${sz}!" "$dst" && return 0
    fi
    if command -v convert >/dev/null 2>&1; then
        convert "$src" -filter Point -resize "${sz}x${sz}!" "$dst" && return 0
    fi
    if command -v sips >/dev/null 2>&1; then
        sips -z "$sz" "$sz" "$src" --out "$dst" >/dev/null && return 0
    fi
    if command -v ffmpeg >/dev/null 2>&1; then
        ffmpeg -y -loglevel error -i "$src" -vf "scale=${sz}:${sz}:flags=neighbor" "$dst" && return 0
    fi
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$src" "$dst" "$sz" <<'PY_ICON_EOF' && return 0
import struct, sys, zlib

src_path, dst_path, target_sz = sys.argv[1], sys.argv[2], int(sys.argv[3])
try:
    from PIL import Image
    im = Image.open(src_path).convert("RGBA")
    im = im.resize((target_sz, target_sz), Image.NEAREST)
    im.save(dst_path, "PNG")
    sys.exit(0)
except ImportError:
    pass

# Pure-Python 8-bit PNG nearest-neighbor scaler (supports RGB/RGBA/Gray/Indexed+tRNS)
with open(src_path, "rb") as f:
    raw = f.read()
if raw[:8] != b"\x89PNG\r\n\x1a\n":
    sys.exit(1)

pos, w, h, bit_depth, color_type, interlace = 8, 0, 0, 8, 6, 0
plte, trns, idat = b"", b"", bytearray()
while pos + 8 <= len(raw):
    length = struct.unpack(">I", raw[pos:pos + 4])[0]
    ctype = raw[pos + 4:pos + 8]
    cdata = raw[pos + 8:pos + 8 + length]
    pos += 12 + length
    if ctype == b"IHDR":
        w, h, bit_depth, color_type, _, _, interlace = struct.unpack(">IIBBBBB", cdata)
    elif ctype == b"PLTE":
        plte = cdata
    elif ctype == b"tRNS":
        trns = cdata
    elif ctype == b"IDAT":
        idat.extend(cdata)
    elif ctype == b"IEND":
        break

if bit_depth != 8 or interlace != 0 or w == 0 or h == 0:
    sys.exit(1)

bpp = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(color_type)
if not bpp:
    sys.exit(1)

dec = zlib.decompress(bytes(idat))
stride = w * bpp
rows = []
prev = bytearray(stride)
idx = 0
for _ in range(h):
    ftype = dec[idx]
    idx += 1
    row = bytearray(dec[idx:idx + stride])
    idx += stride
    if ftype == 1:
        for i in range(bpp, stride):
            row[i] = (row[i] + row[i - bpp]) & 0xFF
    elif ftype == 2:
        for i in range(stride):
            row[i] = (row[i] + prev[i]) & 0xFF
    elif ftype == 3:
        for i in range(stride):
            left = row[i - bpp] if i >= bpp else 0
            row[i] = (row[i] + ((left + prev[i]) >> 1)) & 0xFF
    elif ftype == 4:
        for i in range(stride):
            a = row[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            p = a + b - c
            pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
            pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
            row[i] = (row[i] + pr) & 0xFF
    rows.append(row)
    prev = row

def get_rgba(sx, sy):
    r = rows[sy]
    off = sx * bpp
    if color_type == 6:
        return bytes(r[off:off + 4])
    if color_type == 2:
        return bytes((r[off], r[off + 1], r[off + 2], 255))
    if color_type == 0:
        v = r[off]
        return bytes((v, v, v, 255))
    if color_type == 4:
        v = r[off]
        return bytes((v, v, v, r[off + 1]))
    pi = r[off]
    rgb = plte[pi * 3:pi * 3 + 3] if pi * 3 + 3 <= len(plte) else b"\x00\x00\x00"
    a = trns[pi] if pi < len(trns) else 255
    return rgb + bytes((a,))

out_scanlines = bytearray()
for dy in range(target_sz):
    sy = (dy * h) // target_sz
    out_scanlines.append(0)
    for dx in range(target_sz):
        sx = (dx * w) // target_sz
        out_scanlines.extend(get_rgba(sx, sy))

def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png_out = (
    b"\x89PNG\r\n\x1a\n"
    + chunk(b"IHDR", struct.pack(">IIBBBBB", target_sz, target_sz, 8, 6, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(bytes(out_scanlines), 6))
    + chunk(b"IEND", b"")
)
with open(dst_path, "wb") as f:
    f.write(png_out)
PY_ICON_EOF
    fi
    cp -f "$src" "$dst"
}

ICON_SRC="$ROOT_DIR/omnispeak/unixicon.png"
if [ -f "$ICON_SRC" ]; then
    log "Generating iOS 6 SpringBoard & Spotlight icons from omnispeak/unixicon.png..."
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon.png" 57
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon@2x.png" 114
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon-72.png" 72
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon-72@2x.png" 144
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon-Small.png" 29
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon-Small@2x.png" 58
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon-Small-50.png" 50
    generate_ios6_icon "$ICON_SRC" "$ROOT_DIR/Resources/Icon-Small-50@2x.png" 100
else
    log "Warning: omnispeak/unixicon.png not found; skipping Home Screen icon generation."
fi

# 5b. Launch image for 4-inch iPhones / iPods (1136x640 screens).
#     Without a Default-568h@2x.png iOS runs the app letterboxed in a 480x320 window centred on the
#     568x320 screen, so the touch controls are laid out relative to that centred window instead of the
#     real left and right screen edges. A plain black launch image makes the app use the full screen.
if [ ! -f "$ROOT_DIR/Resources/Default-568h@2x.png" ]; then
    log "Generating Default-568h@2x.png (full-screen 4-inch support)..."
    python3 - "$ROOT_DIR/Resources/Default-568h@2x.png" <<'PY_LAUNCH_EOF'
import struct, sys, zlib

W, H = 640, 1136
raw = b"".join(b"\x00" + b"\x00" * (W * 3) for _ in range(H))   # filter 0 + black RGB rows

def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

png = (
    b"\x89PNG\r\n\x1a\n"
    + chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0))
    + chunk(b"IDAT", zlib.compress(raw, 9))
    + chunk(b"IEND", b"")
)
with open(sys.argv[1], "wb") as f:
    f.write(png)
PY_LAUNCH_EOF
fi

# 6. Build release binary once with Theos
log "Running Theos build (armv7 armv7s)..."
make clean >/dev/null 2>&1 || true
make -j"$JOBS" FINALPACKAGE=1

BIN_PATH="$(find "$ROOT_DIR/.theos/obj" -maxdepth 3 -type f -name "$APP_NAME" | head -n 1 || true)"
if [ -n "$BIN_PATH" ] && [ -f "$BIN_PATH" ]; then
    log "Verifying 32-bit Mach-O slices:"
    "$LIPO_BIN" -info "$BIN_PATH"
    if [ -n "${LDID_BIN:-}" ]; then
        log "Pseudo-signing binary with ldid entitlements..."
        "$LDID_BIN" -Sentitlements.plist "$BIN_PATH"
    fi
fi

# 7. Package deliverables
log "Packaging Debian (.deb) archive via Theos..."
make package FINALPACKAGE=1
log "Packaging .ipa bundle..."
APP_BUNDLE_DIR="$(find "$ROOT_DIR/.theos/obj" -maxdepth 3 -type d -name "${APP_NAME}.app" | head -n 1 || true)"
if [ -n "$APP_BUNDLE_DIR" ] && [ -d "$APP_BUNDLE_DIR" ]; then
    mkdir -p "$ROOT_DIR/packages/Payload"
    rm -rf "$ROOT_DIR/packages/Payload/${APP_NAME}.app"
    cp -R "$APP_BUNDLE_DIR" "$ROOT_DIR/packages/Payload/"
    cp "$ROOT_DIR/Resources/Info.plist" "$ROOT_DIR/packages/Payload/${APP_NAME}.app/Info.plist"
    pushd "$ROOT_DIR/packages" >/dev/null
    zip -qr "${APP_NAME}-1.1.0-ios6-ios6.ipa" Payload
    rm -rf Payload
    popd >/dev/null
    log "IPA created at packages/${APP_NAME}-1.1.0-ios6-ios6.ipa"
else
    die "Could not locate ${APP_NAME}.app in .theos/obj for IPA packaging"
fi

log "Build complete. Install the .deb (it installs ./data into /var/mobile/Documents/Omnispeak/)."
log "Any data not included in ./data can be copied later into the matching keenN folder. (The .ipa has no data and is sandboxed: use the .deb.)"
