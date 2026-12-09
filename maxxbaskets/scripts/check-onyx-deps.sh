#!/usr/bin/env bash
# check-onyx-deps.sh — verify that every external package path the three
# MaxxBaskets packages import is actually deployed on the target chain
# (Onyx testnet by default), BEFORE spending anything on a deploy.
#
# A missing dependency does not block submission (the package parks either
# way), but gpao can only enable a package whose imports are live — a
# package importing a path the chain does not hold anywhere is rejected by
# the oracle without ever becoming callable. So every path below must print
# OK.
#
# Sources of candidate paths:
#   1. direct imports grepped from every *.gno file in this repo;
#   2. the transitive closure gno already downloaded into the modcache
#      ($GNOHOME/pkg/mod) — run `gno test ./...` once first so it is warm.
#
# Own paths (the `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` placeholder and any deployed namespace) are
# excluded: those are what YOU deploy.
#
# Usage:
#   bash scripts/check-onyx-deps.sh                # Onyx
#   REMOTE=https://rpc.gno.land:443 bash scripts/check-onyx-deps.sh
#
# Requires: gnokey on PATH, GNOROOT set (see scripts/setup-wsl.sh).
set -u

REMOTE=${REMOTE:-https://rpc.onyx.testnets.gno.land:443}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GNOHOME=${GNOHOME:-$HOME/.gno}

command -v gnokey >/dev/null || { echo "gnokey not on PATH" >&2; exit 2; }

# ---- 1. collect candidate paths -------------------------------------------
cands=$(mktemp)

# 1a. direct imports from the repo's .gno sources (import blocks and
# single-line imports), both production and test files.
grep -rhoE '"gno\.land/[a-zA-Z0-9_./-]+"' "$ROOT" --include='*.gno' |
	tr -d '"' >> "$cands"

# 1b. transitive closure from the modcache (populated by `gno test ./...`):
# every downloaded gno.land package dir that holds .gno files.
if [ -d "$GNOHOME/pkg/mod/gno.land" ]; then
	find "$GNOHOME/pkg/mod/gno.land" -type f -name '*.gno' -exec dirname {} \; |
		sed "s|^$GNOHOME/pkg/mod/||" >> "$cands"
else
	echo "note: $GNOHOME/pkg/mod is empty; run 'gno test ./...' once first to" >&2
	echo "note: include the transitive closure, not only direct imports" >&2
fi

# Exclude own paths (placeholder namespace during development, the real
# namespace after finalize-repo.sh) and fqname strings (a test quoting
# "realmPath.symbol" looks like a path but has a dot in its last segment;
# real import paths end in a plain directory name). Dedupe, sort.
own1="gno.land/p/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/basketmath"
own2="gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/mxstocks"
own3="gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets"
paths=$(sort -u "$cands" | grep -vE '^gno\.land/(p/r/)?g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/' |
	grep -v "^$own1\$" | grep -v "^$own2\$" | grep -v "^$own3\$" |
	awk -F/ '$NF !~ /\./')
rm -f "$cands"

[ -n "$paths" ] || { echo "no external imports found"; exit 0; }

# ---- 2. probe the chain ----------------------------------------------------
echo "target: $REMOTE"
echo "checking $(printf '%s\n' "$paths" | wc -l) package paths ..."
echo

ok=0; missing=0; failed=0
while IFS= read -r p; do
	out=$(gnokey query vm/qfile --data "$p" --remote "$REMOTE" 2>&1)
	case "$out" in
		*"not available"*|*InvalidPackageError*)
			echo "MISSING  $p"
			missing=$((missing+1))
			;;
		*gnomod.toml*)
			echo "OK       $p"
			ok=$((ok+1))
			;;
		*)
			echo "ERROR    $p (no gnomod.toml and no not-available marker; unexpected output below)"
			echo "$out" | sed 's/^/    /'
			failed=$((failed+1))
			;;
	esac
done <<< "$paths"

echo
echo "summary: $ok OK, $missing MISSING, $failed ERROR"
if [ "$missing" -gt 0 ] || [ "$failed" -gt 0 ]; then
	echo "do not deploy until every path is OK (or you have dropped the import)."
	exit 1
fi
echo "all dependencies are on-chain."
