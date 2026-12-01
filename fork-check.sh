#!/usr/bin/env bash
# NFB-FORK: checks to run after merging upstream NeoFreeBird (see FORK.md).
#   ./fork-check.sh [upstream-ref]     (default: upstream/v7)
set -u
cd "$(dirname "$0")"
UPSTREAM="${1:-upstream/v7}"
BUNDLE="layout/Library/Application Support/BHT/BHTwitter.bundle"
status=0

echo "== Upstream files the fork edits (all marked NFB-FORK)"
git diff --name-only "$UPSTREAM" -- . ':!src/Fork' ':!fork.mk' ':!fork-check.sh' ':!FORK.md' \
    ':!layout/Library/Application Support/BHT/BHTwitter.bundle/en.lproj/Fork.strings' \
    ':!layout/Library/Application Support/BHT/BHTwitter.bundle/ja.lproj/Fork.strings' |
    while read -r file; do
        echo "  $file ($(grep -c 'NFB-FORK' "$file" 2>/dev/null || echo 0) marks)"
    done

echo "== Upstream's string files are untouched"
if git diff --quiet "$UPSTREAM" -- "$BUNDLE"/*.lproj/Localizable.strings; then
    echo "  ok"
else
    echo "  CHANGED: move the fork's strings to Fork.strings"
    status=1
fi

echo "== Fork.strings: same keys in en and ja"
keys() { grep -o '^"[A-Za-z0-9_]*"' "$1" | sort -u; }
missing=$(comm -3 <(keys "$BUNDLE/en.lproj/Fork.strings") \
    <(keys "$BUNDLE/ja.lproj/Fork.strings" | grep -v -F -x -f <(keys "$BUNDLE/en.lproj/Localizable.strings")))
if [ -z "$missing" ]; then echo "  ok"; else echo "$missing" | sed 's/^/  only in one: /'; status=1; fi

echo "== Upstream keys without Japanese (add them to ja.lproj/Fork.strings)"
comm -23 <(keys "$BUNDLE/en.lproj/Localizable.strings") \
    <(cat "$BUNDLE/ja.lproj/Localizable.strings" "$BUNDLE/ja.lproj/Fork.strings" | grep -o '^"[A-Za-z0-9_]*"' | sort -u) |
    sed 's/^/  /'

echo "== Settings anchors (Fork/Core/ForkSettingsRegistry.m) still in upstream's registry"
grep -o '@"after": @"[^"]*"' src/Fork/Core/ForkSettingsRegistry.m | sed 's/.*@"after": @"//; s/"$//' |
    while read -r anchor; do
        if grep -q "@\"$anchor\"" src/Core/BHTSettings.m; then
            echo "  ok      $anchor"
        else
            echo "  MISSING $anchor (its entries go to the end of the page)"
        fi
    done

echo "== Classes the fork declares that upstream now declares too (drop them from Fork/ForkHeaders.h)"
grep -o '^@interface [A-Za-z0-9_]* :' src/Fork/ForkHeaders.h | awk '{print $2}' |
    while read -r cls; do
        if grep -rq "^@interface $cls :" src/Headers; then echo "  $cls"; status=1; fi
    done

exit $status
