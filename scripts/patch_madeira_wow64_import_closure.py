#!/usr/bin/env python3
"""Apply a fast, deterministic WoW64 import-closure audit to pinned Madeira."""
import argparse
from pathlib import Path

START = "# ----------------------------------------------------------- import closure\n"
END_SUFFIX = '    [ "$missing" -eq 0 ]\nfi'
LEGACY_CHECKERS = (
    'echo "$present" | grep -qx "$l" && continue',
    'grep -Fx -- "$l" <<< "$present" >/dev/null && continue',
    'grep -Fxq -- "$l" <<< "$present" && continue',
)
PATCHED_MARKER = "# iDeck: index the farm once and audit every import in one AWK pass."

REPLACEMENT = r'''# ----------------------------------------------------------- import closure
# iDeck: index the farm once and audit every import in one AWK pass.
# The previous implementation started grep/tr for every imported DLL; a
# complete Wine farm can contain tens of thousands of import edges.
WORK="$(mktemp -d "/tmp/ideck-wow64-imports.XXXXXXXX")"
trap 'rm -rf "$WORK"' EXIT
PRESENT_LIST="$WORK/present.txt"
IMPORT_LIST="$WORK/imports.tsv"
: > "$PRESENT_LIST"
: > "$IMPORT_LIST"
file_count=0
for f in "$DEST"/*; do
    [ -f "$f" ] || continue
    name="${f##*/}"
    printf '%s\n' "$name" >> "$PRESENT_LIST"
    file_count=$((file_count + 1))
    case "$f" in *.tlb) continue ;; esac
    dump="$("$OBJDUMP" -p "$f" 2>/dev/null || true)"
    if [ -n "$dump" ]; then
        awk -v base="$name" '
            {
                line = $0
                if (sub(/^[[:space:]]*DLL Name:[[:space:]]*/, "", line) && line != "")
                    print line "\t" base
            }
        ' <<< "$dump" >> "$IMPORT_LIST"
    fi
done
REPORT="$(awk -F '\t' '
    FILENAME == ARGV[1] {
        present[tolower($0)] = 1
        next
    }
    {
        name = tolower($1)
        if (name ~ /^api-ms-win-/ || name ~ /^ext-ms-win-/) next
        if (!(name in present)) {
            printf "missing import: %s -> %s\n", $2, $1
            missing++
        }
    }
    END { printf "SUMMARY:%d\n", missing + 0 }
' "$PRESENT_LIST" "$IMPORT_LIST")"
missing=0
while IFS= read -r line; do
    case "$line" in
        SUMMARY:*) missing="${line#SUMMARY:}" ;;
        *) [ -z "$line" ] || printf '%s\n' "$line" ;;
    esac
done <<< "$REPORT"
echo "== $file_count files in app/Madeira/i386-windows, $missing missing imports =="
skip_dxmt="$(printenv SKIP_DXMT 2>/dev/null || true)"
if [ $# -eq 0 ] && [ -z "$skip_dxmt" ]; then
    [ "$missing" -eq 0 ]
fi'''

def patch(madeira: Path) -> bool:
    script = madeira / "build/wine-i386/build.sh"
    content = script.read_text(encoding="utf-8")
    if content.count(PATCHED_MARKER) == 1:
        return False
    if content.count(START) != 1 or content.count(END_SUFFIX) != 1:
        raise ValueError("Unexpected pinned Madeira WoW64 import-checker boundaries; refusing ambiguous changes")
    start = content.index(START)
    end = content.index(END_SUFFIX, start) + len(END_SUFFIX)
    original = content[start:end]
    matches = sum(original.count(checker) for checker in LEGACY_CHECKERS)
    if matches != 1:
        raise ValueError("Unexpected pinned Madeira WoW64 import-checker source; refusing ambiguous changes")
    script.write_text(content[:start] + REPLACEMENT + content[end:], encoding="utf-8")
    return True


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--madeira", type=Path, required=True)
    args = parser.parse_args()
    changed = patch(args.madeira)
    print(("Optimized" if changed else "Verified") + " WoW64 import closure audit (single AWK pass)")


if __name__ == "__main__":
    main()
