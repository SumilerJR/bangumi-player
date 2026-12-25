#!/bin/sh
set -eu

# 若开发机或 CI 环境已安装开启了 VapourSynth + 完整 libavfilter 的完整版 libmpv，
# 自动将其与全部非系统递归依赖 `.dylib` 打包进应用内（`Contents/Frameworks/mpv_libs/`）并重写 `@rpath`：
# - 保持 `@rpath/Mpv.framework/Versions/A/Mpv` 导出路径不变，确保 Dart FFI 与 media_kit_video 原生纹理层共享同一实例；
# - 完全自包含：消除所有 `/opt/homebrew` / `/usr/local` 绝对路径引用，未安装 Homebrew 的 Mac 也可直接启动运行；
# - 不写入写死 Python 小版本的 VapourSynth 软链，改为在运行时由 Dart 动态探测本机 `libvsscript.dylib` 并注入 `VSSCRIPT_PATH`；
# - 若未安装完整版 `libmpv` 且未设置 `REQUIRE_FULL_LIBMPV=1`，则静默保留默认 `Mpv.framework` 不阻塞轻量构建。

FRAMEWORKS_DIR="${BUILT_PRODUCTS_DIR}/${FRAMEWORKS_FOLDER_PATH}"
MPV_FW="${FRAMEWORKS_DIR}/Mpv.framework"
TARGET_BIN="${MPV_FW}/Versions/A/Mpv"
DEPS_DIR="${FRAMEWORKS_DIR}/mpv_libs"

if [ ! -f "${TARGET_BIN}" ]; then
  exit 0
fi

CANDIDATE=""
if [ -n "${BANGUMI_FULL_LIBMPV_PATH:-}" ] && [ -f "${BANGUMI_FULL_LIBMPV_PATH}" ]; then
  CANDIDATE="${BANGUMI_FULL_LIBMPV_PATH}"
elif [ -f "/opt/homebrew/opt/mpv/lib/libmpv.2.dylib" ]; then
  CANDIDATE="/opt/homebrew/opt/mpv/lib/libmpv.2.dylib"
elif [ -f "/usr/local/opt/mpv/lib/libmpv.2.dylib" ]; then
  CANDIDATE="/usr/local/opt/mpv/lib/libmpv.2.dylib"
fi

if [ -z "${CANDIDATE}" ]; then
  if [ "${REQUIRE_FULL_LIBMPV:-0}" = "1" ]; then
    echo "error: [bangumi_player] REQUIRE_FULL_LIBMPV=1 but full libmpv.2.dylib was not found." >&2
    exit 1
  fi
  echo "note: [bangumi_player] Full libmpv not found; keeping default Mpv.framework."
  exit 0
fi

HOST_ARCH="${NATIVE_ARCH_ACTUAL:-$(uname -m)}"
if ! /usr/bin/lipo -archs "${CANDIDATE}" 2>/dev/null | /usr/bin/grep -qw "${HOST_ARCH}"; then
  if [ "${REQUIRE_FULL_LIBMPV:-0}" = "1" ]; then
    echo "error: [bangumi_player] ${CANDIDATE} does not match arch ${HOST_ARCH}." >&2
    exit 1
  fi
  echo "note: [bangumi_player] ${CANDIDATE} does not match arch ${HOST_ARCH}; keeping default Mpv.framework."
  exit 0
fi

echo "note: [bangumi_player] Bundling self-contained full libmpv (VapourSynth-enabled) from ${CANDIDATE}"

chmod -R u+w "${MPV_FW}"
cp -fL "${CANDIDATE}" "${TARGET_BIN}"
chmod 755 "${TARGET_BIN}"

rm -rf "${DEPS_DIR}"
mkdir -p "${DEPS_DIR}"

SIGN_ID="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [ -z "${SIGN_ID}" ]; then
  SIGN_ID="-"
fi

/usr/bin/python3 - "${CANDIDATE}" "${TARGET_BIN}" "${DEPS_DIR}" "${SIGN_ID}" <<'PY'
import os
import shutil
import subprocess
import sys

orig_mpv = os.path.realpath(sys.argv[1])
target_mpv = sys.argv[2]
deps_dir = sys.argv[3]
sign_id = sys.argv[4]

def run(cmd, check=True):
    return subprocess.run(cmd, check=check, capture_output=True, text=True)

def list_rpaths(binary_path):
    res = run(['otool', '-l', binary_path])
    rpaths = []
    lines = res.stdout.splitlines()
    for i, line in enumerate(lines):
        if 'cmd LC_RPATH' in line:
            for j in range(i + 1, min(i + 6, len(lines))):
                s = lines[j].strip()
                if s.startswith('path '):
                    rpaths.append(s[5:].split(' (offset')[0].strip())
                    break
    return rpaths

def list_deps(binary_path):
    res = run(['otool', '-L', binary_path])
    deps = []
    for line in res.stdout.splitlines()[1:]:
        dep = line.strip().split(' (compatibility version')[0].strip()
        if dep:
            deps.append(dep)
    return deps

def is_system_dep(dep):
    return (
        dep.startswith('/System/')
        or dep.startswith('/usr/lib/')
        or dep.startswith('@rpath/Mpv.framework/')
    )

def resolve_dep_path(dep, loader_real_path, loader_rpaths):
    if dep.startswith('/'):
        return dep if os.path.exists(dep) else None
    if dep.startswith('@loader_path/'):
        rel = dep[len('@loader_path/'):]
        cand = os.path.normpath(os.path.join(os.path.dirname(loader_real_path), rel))
        return cand if os.path.exists(cand) else None
    if dep.startswith('@rpath/'):
        rel = dep[len('@rpath/'):]
        search_dirs = []
        for rp in loader_rpaths:
            if rp.startswith('@loader_path'):
                rp = os.path.normpath(
                    os.path.join(os.path.dirname(loader_real_path), rp[len('@loader_path'):].lstrip('/'))
                )
            search_dirs.append(rp)
        search_dirs.extend([
            os.path.dirname(loader_real_path),
            '/opt/homebrew/lib',
            '/usr/local/lib',
        ])
        for d in search_dirs:
            cand = os.path.join(d, rel)
            if os.path.exists(cand):
                return cand
    return None

# Map canonical realpath -> bundled filename in deps_dir, and track soname aliases.
real_to_bundled = {}
aliases = {}  # alias_name -> canonical_bundled_name
queue = [(orig_mpv, target_mpv)]
visited_sources = {orig_mpv}
rewrites = {}  # bundled_path -> list[(old_dep, new_dep)]

while queue:
    src_real, dst_bin = queue.pop(0)
    rpaths = list_rpaths(src_real)
    dep_changes = []
    for dep in list_deps(src_real):
        if is_system_dep(dep):
            continue
        resolved = resolve_dep_path(dep, src_real, rpaths)
        if not resolved:
            continue
        dep_real = os.path.realpath(resolved)
        # Skip self-reference (LC_ID_DYLIB sometimes appears on line 1 for dylibs, handled above)
        if dep_real == src_real:
            continue
        requested_name = os.path.basename(dep)
        canonical_name = os.path.basename(dep_real)

        if dep_real not in real_to_bundled:
            bundled_path = os.path.join(deps_dir, canonical_name)
            shutil.copyfile(dep_real, bundled_path)
            os.chmod(bundled_path, 0o755)
            real_to_bundled[dep_real] = canonical_name
            if dep_real not in visited_sources:
                visited_sources.add(dep_real)
                queue.append((dep_real, bundled_path))

        bundled_canonical = real_to_bundled[dep_real]
        if requested_name != bundled_canonical:
            aliases[requested_name] = bundled_canonical

        new_dep = f'@rpath/{requested_name}'
        if dep != new_dep:
            dep_changes.append((dep, new_dep))
    rewrites[dst_bin] = dep_changes

# Create relative symlinks for soname aliases inside deps_dir (zero duplicated binary bytes)
for alias_name, canonical_name in aliases.items():
    alias_path = os.path.join(deps_dir, alias_name)
    if not os.path.lexists(alias_path):
        os.symlink(canonical_name, alias_path)

# Patch Mpv binary id, rpaths, and load commands
run(['install_name_tool', '-id', '@rpath/Mpv.framework/Versions/A/Mpv', target_mpv])
existing_mpv_rpaths = set(list_rpaths(target_mpv))
for needed_rpath in ('@loader_path/../../../mpv_libs', '@loader_path/../../..'):
    if needed_rpath not in existing_mpv_rpaths:
        run(['install_name_tool', '-add_rpath', needed_rpath, target_mpv], check=False)
for old_dep, new_dep in rewrites.get(target_mpv, []):
    run(['install_name_tool', '-change', old_dep, new_dep, target_mpv])

# Patch every bundled dylib id, rpath, and load commands
bundled_files = sorted(set(real_to_bundled.values()))
for name in bundled_files:
    path = os.path.join(deps_dir, name)
    run(['install_name_tool', '-id', f'@rpath/{name}', path])
    existing_rp = set(list_rpaths(path))
    if '@loader_path' not in existing_rp:
        run(['install_name_tool', '-add_rpath', '@loader_path', path], check=False)
    for old_dep, new_dep in rewrites.get(path, []):
        run(['install_name_tool', '-change', old_dep, new_dep, path])

# Verify zero external /opt/homebrew or /usr/local links remain anywhere
leaks = []
for check_bin in [target_mpv] + [os.path.join(deps_dir, n) for n in bundled_files]:
    for dep in list_deps(check_bin):
        if dep.startswith('/opt/homebrew') or dep.startswith('/usr/local'):
            leaks.append(f'{os.path.basename(check_bin)} -> {dep}')
if leaks:
    sys.stderr.write('error: [bangumi_player] Non-portable dylib links remain:\n  ' + '\n  '.join(leaks) + '\n')
    sys.exit(1)

# Re-sign every bundled dylib first, then Mpv.framework
for name in bundled_files:
    run(['/usr/bin/codesign', '--force', '--sign', sign_id, '--timestamp=none', os.path.join(deps_dir, name)])

print(f'note: [bangumi_player] Bundled {len(bundled_files)} self-contained dylibs + {len(aliases)} soname aliases into mpv_libs/.')
PY

# 清理历史遗留的写死软链（运行期已改由 VSSCRIPT_PATH 动态定位本机 VapourSynth）
rm -f "${FRAMEWORKS_DIR}/libvapoursynth-script.dylib"

/usr/bin/codesign --force --sign "${SIGN_ID}" --timestamp=none "${MPV_FW}"
