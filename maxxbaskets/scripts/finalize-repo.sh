#!/usr/bin/env bash
# finalize-repo.sh — run ONCE after a successful deployment. Replaces the
# `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` namespace placeholder with your real namespace (the same sed
# deploy.sh applies, so the repo matches what is on chain), re-runs the
# full test suite and lint under the real namespace, and prints the git
# commands to commit and push. It never runs git itself.
#
# Usage:
#   NS=g1abcd... bash scripts/finalize-repo.sh
#
# NS is the namespace you DEPLOYED under (your g1 address or registered
# username). deploy.sh's own guard intentionally keeps its `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6`
# literal, so deploy.sh is excluded from the rewrite exactly as there.
set -euo pipefail

NS=${NS:?Set NS=<the namespace you deployed under (g1 address or username)>}
case "$NS" in
g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 | */* | *" "*)
	echo "NS must be the bare namespace segment (no slashes/spaces), not the placeholder" >&2
	exit 2
	;;
esac

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

echo "== 1. namespace: g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 -> $NS"
grep -rl g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 . --exclude-dir=.git --exclude=deploy.sh |
	xargs -r sed -i "s/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/$NS/g"
# deploy.sh mentions the placeholder only in its NS guard; make sure the
# working tree itself is clean while keeping that guard intact.
if grep -rq g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 . --exclude-dir=.git --exclude=deploy.sh; then
	echo "failed: g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 still present" >&2
	exit 1
fi
echo "done (deploy.sh keeps its own g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 guard by design)"

echo "== 2. re-run the suite under the real namespace"
gno test ./...
gno lint ./...
echo "tests and lint clean under gno.land/{p,r}/$NS"

cat <<EOF

== 3. commit and push (review first; this script never runs git)
  git status                       # see exactly what the rewrite touched
  git diff                         # every line should differ only in the namespace
  git add -A
  git commit -m "Deploy MaxxBaskets under $NS: finalize namespace"
  git push

Then record the deployment in README.md ("Live deployment") and, if you
like, tag it:  git tag deploy-$NS && git push --tags
EOF
