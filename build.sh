#!/usr/bin/env sh

set -eu

ROOT=$(cd "$(dirname "$0")" && pwd)
VERSION=$(sed -n 's/^version=//p' "$ROOT/module.prop" | head -n 1)
OUT=${1:-"$ROOT/PLF110-Touch-Rate-Sync-${VERSION}.zip"}
FILES="
    module.prop
    config.conf
    service.sh
    action.sh
    uninstall.sh
    README.md
    README.zh-CN.md
    LICENSE
    changelog.md
    update.json
    assets/IMG_20261003_094440.webp
    assets/brand-icon.webp
    bin/collect_diag.sh
    bin/touch_rate_daemon.sh
    bin/rate_logic.sh
    bin/device_check.sh
"

cd "$ROOT"
for file in $FILES; do
    if [ ! -f "$file" ]; then
        printf 'missing module file: %s\n' "$file" >&2
        exit 1
    fi
done

TMP_OUT="$OUT.tmp.$$"
rm -f "$TMP_OUT"
if zip -r9 "$TMP_OUT" $FILES; then
    mv -f "$TMP_OUT" "$OUT"
else
    rm -f "$TMP_OUT"
    exit 1
fi
