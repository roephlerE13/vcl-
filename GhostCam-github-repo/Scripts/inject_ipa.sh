#!/bin/bash
#
# Inject CamGhost.dylib vào một IPA ĐÃ DECRYPT.
# IPA tải từ App Store bị mã hoá FairPlay -> inject vào là crash ngay.
#
#   ./Scripts/inject_ipa.sh <input.ipa> [TenBinary]
#   -> out/<TenApp>_CamGhost.ipa
#
set -euo pipefail
cd "$(dirname "$0")/.."

IPA="${1:-}"
BIN_NAME="${2:-}"
DY="build/CamGhost.dylib"

if [ -z "$IPA" ]; then
  echo "usage: ./Scripts/inject_ipa.sh <input.ipa> [TenBinary]"
  exit 1
fi
[ -f "$IPA" ] || { echo "không thấy file $IPA"; exit 1; }
[ -f "$DY" ] || { echo "chưa có $DY — chạy ./Scripts/build_dylib.sh trước"; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "==> giải nén"
unzip -q "$IPA" -d "$WORK"

APP=$(find "$WORK/Payload" -maxdepth 1 -name "*.app" | head -1)
[ -n "$APP" ] || { echo "không thấy Payload/*.app trong IPA"; exit 1; }

APP_NAME=$(basename "$APP" .app)
BIN_NAME="${BIN_NAME:-$APP_NAME}"
BIN="$APP/$BIN_NAME"
[ -f "$BIN" ] || { echo "không thấy binary: $BIN (xem lại tên binary trong .app)"; exit 1; }

echo "==> copy dylib vào .app"
cp "$DY" "$APP/CamGhost.dylib"
chmod 755 "$APP/CamGhost.dylib"

echo "==> thêm load command"
if ! command -v insert_dylib >/dev/null 2>&1; then
  TMPTOOL=$(mktemp -d)
  curl -sL -o "$TMPTOOL/idl.tar.gz" \
    https://github.com/Tyilo/insert_dylib/archive/refs/heads/master.tar.gz
  tar xzf "$TMPTOOL/idl.tar.gz" -C "$TMPTOOL"
  clang "$TMPTOOL/insert_dylib-master/insert_dylib/main.c" -o "$TMPTOOL/insert_dylib"
  export PATH="$TMPTOOL:$PATH"
fi

if ! insert_dylib --strip-codesig --inplace --all-yes "@executable_path/CamGhost.dylib" "$BIN"; then
  echo ""
  echo "!! insert_dylib thất bại."
  echo "   - Kiểm tra IPA đã decrypt chưa (IPA App Store còn FairPlay -> không sửa được header)."
  echo "   - Kiểm tra 'binary_name' đúng chưa."
  echo "   - Một số binary arm64 hết chỗ trong header (không đủ padding) -> cần optool hoặc"
  echo "     build dylib thành .framework rồi nhúng, gửi mình biết app nào để xử lý riêng."
  exit 1
fi

echo "==> dọn chữ ký cũ"
find "$APP" -name "_CodeSignature" -type d -exec rm -rf {} + 2>/dev/null || true
rm -f "$APP/embedded.mobileprovision"

if command -v ldid >/dev/null 2>&1; then
  echo "==> ký ad-hoc (ldid)"
  ldid -S "$BIN" || true
  ldid -S "$APP/CamGhost.dylib" || true
fi

echo "==> kiểm tra load command"
otool -L "$BIN" | grep -q "CamGhost.dylib" || { echo "inject thất bại"; exit 1; }
otool -L "$BIN" | grep "CamGhost.dylib"

echo "==> đóng gói IPA"
mkdir -p out
OUT="out/${APP_NAME}_CamGhost.ipa"
rm -f "$OUT"
(cd "$WORK" && zip -qry "$OLDPWD/$OUT" Payload)

ls -lh "$OUT"
echo "OK -> $(pwd)/$OUT"
