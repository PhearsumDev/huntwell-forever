#!/usr/bin/env bash
# bash tools/build.sh 0.13.2  ->  Huntwell-0.13.2.zip and notes.md (that version's changelog)
set -euo pipefail
cd "$(dirname "$0")/.."
v="$1"
grep -q "^## Version: $v\r\?$" Huntwell/Huntwell.toc || { echo "Huntwell.toc isn't at version $v"; exit 1; }
grep -qF "HW.VERSION = \"$v\"" Huntwell/Core.lua || { echo "Core.lua isn't at version $v"; exit 1; }
awk -v h="## $v" '$0 == h { on = 1; next } /^## / { on = 0 } on' CHANGELOG.md > notes.md
[ -s notes.md ] || { echo "CHANGELOG.md has nothing for $v"; exit 1; }
rm -f "Huntwell-$v.zip"
zip -qr "Huntwell-$v.zip" Huntwell
echo "Huntwell-$v.zip"
