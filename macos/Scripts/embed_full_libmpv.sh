#!/bin/sh
set -eu

# 若开发机或打包环境已安装开启了 VapourSynth + 完整 libavfilter 的完整版 libmpv，
# 自动将其嵌入应用包内的 Mpv.framework（保持 @rpath/Mpv.framework/Versions/A/Mpv 导出路径不变，
# 确保 Dart FFI 与 media_kit_video 原生纹理层共享同一个完整版 libmpv 实例）；
# 若未安装（例如轻量级 CI 环境），则静默保留 media_kit_libs_macos_video 默认框架，不阻塞构建。

FRAMEWORKS_DIR="${BUILT_PRODUCTS_DIR}/${FRAMEWORKS_FOLDER_PATH}"
MPV_FW="${FRAMEWORKS_DIR}/Mpv.framework"
TARGET_BIN="${MPV_FW}/Versions/A/Mpv"

if [ ! -f "${TARGET_BIN}" ]; then
  exit 0
fi

CANDIDATE=""
BREW_PREFIX=""
if [ -n "${BANGUMI_FULL_LIBMPV_PATH:-}" ] && [ -f "${BANGUMI_FULL_LIBMPV_PATH}" ]; then
  CANDIDATE="${BANGUMI_FULL_LIBMPV_PATH}"
elif [ -f "/opt/homebrew/opt/mpv/lib/libmpv.2.dylib" ]; then
  CANDIDATE="/opt/homebrew/opt/mpv/lib/libmpv.2.dylib"
  BREW_PREFIX="/opt/homebrew"
elif [ -f "/usr/local/opt/mpv/lib/libmpv.2.dylib" ]; then
  CANDIDATE="/usr/local/opt/mpv/lib/libmpv.2.dylib"
  BREW_PREFIX="/usr/local"
fi

if [ -z "${CANDIDATE}" ]; then
  echo "note: [bangumi_player] Full libmpv not found; keeping default Mpv.framework."
  exit 0
fi

HOST_ARCH="${NATIVE_ARCH_ACTUAL:-$(uname -m)}"
if ! /usr/bin/lipo -archs "${CANDIDATE}" 2>/dev/null | /usr/bin/grep -qw "${HOST_ARCH}"; then
  echo "note: [bangumi_player] ${CANDIDATE} does not match arch ${HOST_ARCH}; keeping default Mpv.framework."
  exit 0
fi

echo "note: [bangumi_player] Upgrading Mpv.framework with full VapourSynth-enabled libmpv from ${CANDIDATE}"

chmod -R u+w "${MPV_FW}"
cp -fL "${CANDIDATE}" "${TARGET_BIN}"
chmod 755 "${TARGET_BIN}"

/usr/bin/install_name_tool -id "@rpath/Mpv.framework/Versions/A/Mpv" "${TARGET_BIN}"
/usr/bin/install_name_tool -add_rpath "@loader_path/../../.." "${TARGET_BIN}" 2>/dev/null || true
if [ -n "${BREW_PREFIX}" ]; then
  /usr/bin/install_name_tool -add_rpath "${BREW_PREFIX}/lib" "${TARGET_BIN}" 2>/dev/null || true
fi

# VapourSynth R70+ 将 VSScript 库命名为 libvsscript.dylib，而 mpv 通过 dlopen("libvapoursynth-script.dylib") 加载；
# 在 Frameworks 目录自动桥接 libvapoursynth-script.dylib 并确保 ~/.config/vapoursynth/vapoursynth.toml 已初始化。
if [ -n "${BREW_PREFIX}" ] && [ -d "${BREW_PREFIX}/opt/vapoursynth" ]; then
  VSSCRIPT_LIB="$(/usr/bin/find -L "${BREW_PREFIX}/opt/vapoursynth" -name "libvsscript.dylib" 2>/dev/null | /usr/bin/head -n 1 || true)"
  if [ -n "${VSSCRIPT_LIB}" ] && [ -f "${VSSCRIPT_LIB}" ]; then
    ln -sf "${VSSCRIPT_LIB}" "${FRAMEWORKS_DIR}/libvapoursynth-script.dylib"
  fi
  if [ ! -f "${HOME}/.config/vapoursynth/vapoursynth.toml" ] && [ -x "${BREW_PREFIX}/opt/vapoursynth/libexec/bin/vapoursynth" ]; then
    "${BREW_PREFIX}/opt/vapoursynth/libexec/bin/vapoursynth" config >/dev/null 2>&1 || true
  fi
fi

SIGN_ID="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [ -z "${SIGN_ID}" ]; then
  SIGN_ID="-"
fi
/usr/bin/codesign --force --sign "${SIGN_ID}" --timestamp=none "${MPV_FW}"
