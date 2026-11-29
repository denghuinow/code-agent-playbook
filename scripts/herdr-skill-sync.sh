#!/usr/bin/env bash
# Generate from the installed Herdr version; fail closed on incompatible upstream changes.
set -euo pipefail
base=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
bin=${HERDR_BIN:-"$HOME/.local/bin/herdr"}
dest=${HERDR_SKILL_DEST:-"$HOME/.agents/skills/herdr/SKILL.md"}
patch_file=${HERDR_SKILL_PATCH:-"$base/patches/herdr-skill-external.patch"}
[[ -x "$bin" && -r "$patch_file" ]] || { echo "Missing Herdr binary or adaptation patch" >&2; exit 1; }
mkdir -p -- "$(dirname -- "$dest")"
tmp=$(mktemp -- "$(dirname -- "$dest")/.herdr-skill.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
"$bin" --skill > "$tmp"
[[ -s "$tmp" ]] || { echo "Empty upstream skill" >&2; exit 1; }
# No fuzzy matching or reversed patch; existing destination remains untouched on failure.
patch --batch --forward --fuzz=0 --no-backup-if-mismatch --reject-file=- "$tmp" < "$patch_file"
grep -Fq '## Caller context (local deployment adaptation)' "$tmp"
chmod 0644 "$tmp"
mv -fT -- "$tmp" "$dest"
echo "Updated adapted Herdr skill: $dest"
