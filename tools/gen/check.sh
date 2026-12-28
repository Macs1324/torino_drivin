#!/usr/bin/env bash
# check.sh: every paid file listed in data/manifest/gen.tsv is on disk, unchanged and tracked in git, and no paid file is unlisted.
set -euo pipefail
cd "$(dirname "$0")/../.."
bad=0; say() { echo "paid assets: $*" >&2; bad=1; }
want=$(tail -n +2 data/manifest/gen.tsv | cut -f1 | LC_ALL=C sort)
have=$(git ls-files data/raw/gen | sed 's|^data/raw/||' | LC_ALL=C sort)
disk=$(find data/raw/gen -type f ! -name .lock -printf 'gen/%P\n' | LC_ALL=C sort)
while read -r f; do [[ -z $f ]] || say "not tracked in git: $f"; done < <(LC_ALL=C comm -23 <(printf '%s\n%s\n' "$want" "$disk" | LC_ALL=C sort -u) <(echo "$have"))
while read -r f; do [[ -z $f || $f == gen/spend.tsv ]] || say "no row in gen.tsv: $f"; done < <(LC_ALL=C comm -13 <(echo "$want") <(echo "$disk"))
tail -n +2 data/manifest/gen.tsv | awk -F'\t' '{print $4 "  data/raw/" $1}' | sha256sum --quiet -c - || say "changed or missing files, see above"
((bad)) || echo "paid assets: $(wc -l <<<"$want") files present, unchanged and tracked"
exit $bad
