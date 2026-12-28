#!/bin/bash
# 打包米洛：编好的主程序 + 大脑 → Milo.app（Developer ID 签名），加 --dmg 再做成安装包。
#
#   scripts/pack.sh 主程序 输出目录 [--dmg]
#
#   MILO_BUNDLE_ID   程序标识（默认 io.github.milo.assistant）
#   MILO_NAME        文件名（默认 Milo）
#   MILO_BASE        已经装好的那份，从里面拿 Python 运行环境
#   MILO_SIGN_ID     签名证书的名字
#   MILO_FORBIDDEN   包里不许出现的字（正则），比如你自己的机器名
#
# 主程序是 `swift build -c release --product FreefallApp` 的产物。Python 运行环境沿用本机装着的那份
# （从零做一份用 build_dmg.sh，要联网下载）。包里不放任何密钥、地址和个人设置：那些都在各台机器自己的
# 钥匙串和 ~/.freefall 里；打完会逐个文件查一遍，查到就停。
# 只签名、不公证：给别人的 Mac 用之前还要用苹果账号公证。
set -euo pipefail
EXE=$1 OUT=$2 ROOT=$(cd "$(dirname "$0")/.." && pwd)
NAME=${MILO_NAME:-Milo}
for BASE in "${MILO_BASE:-}" /Applications/Milo.app /Applications/米洛.app /Applications/Freefall.app; do [ -d "$BASE/Contents/Resources/brain" ] && break; done
[ -d "$BASE/Contents/Resources/brain" ] || { echo "没找到带 Python 运行环境的程序，用 MILO_BASE 指一下"; exit 1; }
APP=$OUT/$NAME.app RES=$APP/Contents/Resources
mkdir -p "$OUT"
[ ! -e "$APP" ] || { echo "$APP 已经有了，先挪开"; exit 1; }
mkdir -p "$APP/Contents/MacOS" "$RES"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp "$ROOT/app/Resources/Freefall-Info.plist" "$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "${MILO_BUNDLE_ID:-io.github.milo.assistant}" "$APP/Contents/Info.plist"
cp "$ROOT/app/Resources/AppIcon.icns" "$ROOT/src/freefall/model_picks.json" "$ROOT/LICENSE" "$RES/"
cp -R "$ROOT/../shared/secretaries" "$ROOT/app/Resources/i18n" "$ROOT"/app/Resources/*.lproj "$RES/"
cp "$EXE" "$APP/Contents/MacOS/Freefall"
strip -S "$APP/Contents/MacOS/Freefall"
rsync -a --exclude __pycache__ "$BASE/Contents/Resources/brain" "$RES/"
SITE=$(echo "$RES"/brain/python/lib/python*/site-packages)
rsync -a --delete --exclude __pycache__ "$ROOT/src/freefall/" "$SITE/freefall/"
cp "$ROOT/LICENSE" "$SITE/freefall/LICENSE"

echo "== 查密钥和个人信息"
# 自己写的文件里不许有家目录、家里的地址和机器名；所有文件里不许有像密钥的长串。
OWN=("$APP/Contents/Info.plist" "$APP/Contents/MacOS" "$SITE/freefall" "$RES/model_picks.json")
if grep -rlaE "/Users/$USER${MILO_FORBIDDEN:+|$MILO_FORBIDDEN}" "${OWN[@]}"; then echo "上面这些文件里有个人信息，不打包"; exit 1; fi
if grep -rlaE "Bearer [A-Za-z0-9_-]{32,}|sk-(or-|ant-|proj-)[A-Za-z0-9_-]{24,}|-----BEGIN [A-Z ]*PRIVATE KEY-----[A-Za-z0-9+/=[:space:]]{200}" "${OWN[@]}"; then echo "上面这些文件里有密钥，不打包"; exit 1; fi
if find "$APP" \( -name "relay.json" -o -name "memory.json" -o -name "tasks.sqlite" -o -name ".env" -o -name "*.pem" -path "*freefall*" -o -name "accounts.json" \) | grep .; then echo "上面这些是个人设置，不打包"; exit 1; fi
echo 干净

ID=${MILO_SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}
[ -n "$ID" ] || { echo "没有 Developer ID 签名证书"; exit 1; }
[ "${3:-}" = --dmg ] || export MILO_FAST_SIGN=1  # 自己装不用等苹果的时间戳服务
python3 "$ROOT/scripts/dmg_brain.py" sign --app "$APP" --identity "$ID" --work "$OUT/work"
codesign --verify --deep --strict "$APP" && echo "签名有效"
rm -r "$OUT/work" 2>/dev/null || true

if [ "${3:-}" = --dmg ]; then
  mkdir "$OUT/dmg"
  ditto "$APP" "$OUT/dmg/$NAME.app"
  ln -s /Applications "$OUT/dmg/Applications"
  cp "$ROOT/../LICENSE" "$OUT/dmg/LICENSE.txt"
  cat > "$OUT/dmg/安装前必读-正版防病毒与许可协议.txt" <<'EOF'
====================================================================
米洛 Milo — 安装前必读（纯开源 · 纯免费 · 防盗版木马提醒）
====================================================================

1. 纯开源、纯免费，谨防非正版木马病毒与恶意插件！
   米洛具备查看屏幕与替你点击操作的能力，切勿从任何网盘、群文件、
   第三方下载站获取非正版或二次打包版本，极易遭遇木马病毒、恶意
   插件与窃密远控风险！
   唯一官方正版下载渠道：https://github.com/xijie-su/milo/releases
   安装前请核对 SHA-256 校验值：shasum -a 256 Milo-Mac.dmg

2. 开源与商业许可协议（详见同目录 LICENSE.txt）
   - 个人及年营收 100 万美元以下（含关联公司合并口径）的团队/机构：
     纯开源、纯免费使用与修改。
   - 年营收超过 100 万美元的商业机构：
     须先联系作者通过邮件协商取得书面商业授权。
     联系获取商业授权邮箱：在米洛内打开「设置 › 关于 › 留言给开发者」，
     或在 https://github.com/xijie-su/milo 提交联系说明。
   - 上游 Freefall / OpenPhoneUse 原始代码保留 MIT 许可。

3. 安装方法
   将 Milo.app 拖入右侧 Applications（应用程序）文件夹即可。
   （若系统提示未公证：右键点开或前往 系统设置 › 隐私与安全性 › 仍要打开）

--------------------------------------------------------------------
Milo — Read Before Installing (Open Source, Free & Security Notice)
--------------------------------------------------------------------
- 100% open source and free for individuals and entities with annual
  gross revenue up to USD $1,000,000.
- Commercial entities with annual gross revenue over USD $1,000,000
  must obtain a commercial license via email negotiation (contact via
  Settings > About > Write to the developer, or github.com/xijie-su/milo).
- SECURITY WARNING: Never download unofficial copies. Tampered screen-
  control builds pose severe risks of trojans, viruses, and malicious
  plugins. Official releases ONLY: https://github.com/xijie-su/milo/releases
EOF
  hdiutil create -quiet -volname "$NAME" -srcfolder "$OUT/dmg" -fs APFS -format ULMO -ov "$OUT/$NAME.dmg"
  rm -r "$OUT/dmg"
  codesign --force --timestamp --sign "$ID" "$OUT/$NAME.dmg"
  hdiutil verify -quiet "$OUT/$NAME.dmg" && ls -lh "$OUT/$NAME.dmg"
fi
