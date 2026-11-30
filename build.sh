#!/usr/bin/env bash
# HYBOX 官网自动构建脚本
# 读取 version.txt -> 从 Gitee Release 拉 APK -> 校验并计算 SHA-256
# -> 精确替换 index.html 字段 -> 生成 dist/ -> 自检。
set -euo pipefail

# ---------------------------------------------------------------- 版本读取
VER=$(tr -d ' \r\n' < version.txt)
if [[ ! "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "ERROR: version.txt 内容非法（应为 x.y.z）: '$VER'" >&2
  exit 1
fi

# 基线文件中的旧值：仓库内 index.html 锁定为 2.8.6，换版只改 version.txt
OLD_VER="2.8.6"
OLD_SHA="1ed67a88c9e9079af98720b3dd85d4c6408af9f83aef6fd499c9962d94ba72aa"

APK_NAME="HYBOX_v${VER}_arm64.apk"
APK_URL_PRIMARY="https://github.com/ManGan1996/hybox-site/releases/download/v${VER}/Hybox_v${VER}_Danmaku.apk"
APK_URL_FALLBACK="https://gitee.com/hyin0315/hybox-release/releases/download/v${VER}/Hybox_v${VER}_Danmaku.apk"
APK_FILE="download/${APK_NAME}"

# ---------------------------------------------------------------- 下载 APK
mkdir -p download
rm -f "$APK_FILE"
download_ok=0
for attempt in 1 2 3; do
  if [ "$attempt" -le 2 ]; then SRC="$APK_URL_PRIMARY"; else SRC="$APK_URL_FALLBACK"; fi
  echo "[1/5] 下载 APK（第 ${attempt}/3 次）: ${SRC}"
  if curl -fL --connect-timeout 20 --max-time 300 -o "$APK_FILE" "$SRC"; then
    download_ok=1
    break
  fi
  rm -f "$APK_FILE"
done
if [[ "$download_ok" -ne 1 ]]; then
  echo "ERROR: APK 下载失败（已尝试 3 次）" >&2
  exit 1
fi

# ---------------------------------------------------------------- 校验 APK
apk_size=$(stat -c %s "$APK_FILE" 2>/dev/null || stat -f %z "$APK_FILE")
if [[ -z "$apk_size" || "$apk_size" -lt 1048576 ]]; then
  echo "ERROR: APK 大小异常: ${apk_size:-unknown} bytes" >&2
  exit 1
fi
magic=$(head -c 2 "$APK_FILE" | od -An -tx1 | tr -d ' \n')
if [[ "$magic" != "504b" ]]; then
  echo "ERROR: APK 魔数不是 PK（实际: ${magic:-empty}）" >&2
  exit 1
fi
echo "[2/5] APK 校验通过: size=${apk_size} bytes magic=PK"

# ---------------------------------------------------------------- 计算 SHA-256
if command -v sha256sum >/dev/null 2>&1; then
  SHA=$(sha256sum "$APK_FILE" | awk '{print $1}')
else
  SHA=$(python3 -c 'import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$APK_FILE")
fi
if [[ ! "$SHA" =~ ^[0-9a-f]{64}$ ]]; then
  echo "ERROR: SHA-256 计算异常: '$SHA'" >&2
  exit 1
fi
echo "[3/5] SHA-256=${SHA}"

# ---------------------------------------------------------------- 生成 dist/index.html
rm -rf dist
mkdir -p dist/download
cp index.html dist/index.html
python3 - "$VER" "$SHA" "$OLD_VER" "$OLD_SHA" <<'PY'
"""精确替换 dist/index.html 中的版本号、SHA-256 与下载链接。"""
import sys
from pathlib import Path

ver, sha, old_ver, old_sha = sys.argv[1:5]
path = Path("dist/index.html")
with open(path, "r", encoding="utf-8", newline="") as fh:
    text = fh.read()

# 1) SHA-256：显示值 + JS var，共 2 处
n_sha = text.count(old_sha)
text = text.replace(old_sha, sha)
# 2) 带 v 的版本号：og:description / 顶部 ver / 规格说明 / 下载 href /
#    download 属性 / 文件名说明行 / 页脚，共 7 处
total_ver = text.count(old_ver)
n_ver = text.count("v" + old_ver)
text = text.replace("v" + old_ver, "v" + ver)
# 3) 不带 v 的版本号：spec-v，共 1 处（用差值统计，避免 VER==OLD_VER 时重复计数）
n_bare = total_ver - n_ver
text = text.replace(old_ver, ver)

with open(path, "w", encoding="utf-8", newline="") as fh:
    fh.write(text)

print(f"[4/5] 字段替换: sha={n_sha} v-version={n_ver} bare-version={n_bare}")
PY

# ---------------------------------------------------------------- 拷贝资源与 APK
cp -R assets dist/assets
cp "$APK_FILE" "dist/download/${APK_NAME}"

# ---------------------------------------------------------------- 自检
if [[ "$VER" != "$OLD_VER" ]]; then
  leftover=$(grep -c "2\.8\.6" dist/index.html || true)
  if [[ "$leftover" -ne 0 ]]; then
    echo "ERROR: dist/index.html 仍残留 ${leftover} 行旧版本号 2.8.6" >&2
    exit 1
  fi
  echo "自检: 旧版本号残留检查 OK（0 行）"
else
  echo "自检: VER=2.8.6，跳过旧版本号残留检查"
fi

sha_count=$(grep -o "$SHA" dist/index.html | wc -l || true)
if [[ "$sha_count" -ne 2 ]]; then
  echo "ERROR: 新 SHA-256 出现 ${sha_count} 次（期望 2 次）" >&2
  exit 1
fi
echo "自检: 新 SHA-256 出现 2 次 OK"

if [[ ! -s "dist/download/${APK_NAME}" ]]; then
  echo "ERROR: dist/download/${APK_NAME} 缺失或为空" >&2
  exit 1
fi
echo "自检: dist APK 存在且非空 OK"

echo "BUILD OK version=${VER} sha256=${SHA}"
echo "APK size=${apk_size} bytes"
echo "=== dist 文件清单 ==="
find dist -type f -printf '%p  %s bytes\n' | sort
