#!/usr/bin/env bash
# deploy.sh — replace the `changeme` namespace placeholder with a real
# one, prove the whole tree still passes under it, then submit the three
# packages to the Gno Onyx testnet in dependency order and print the
# page URLs.
#
# Usage:
#   NS=<namespace> FROM=<key-name> bash deploy.sh               # deploy
#   NS=<namespace> bash deploy.sh --check                       # dress rehearsal, no network
#   NS=<namespace> FROM=<key-name> bash deploy.sh --simulate    # real chain, no broadcast
#
# NS    the namespace segment to deploy under: your g1 address (always
#       allowed, no registration needed) or your registered username
#       (lowercase; r/sys/names enforces name ownership from block 1, so
#       the name must be yours).
# FROM  gnokey account name that signs and pays. Needs testnet GNOT for
#       a real deploy — the faucet hub linked from the testnet home page
#       (https://faucet.gno.land). NEVER pass a key or mnemonic here;
#       FROM is a key NAME from your local keystore only.
#
# Modes:
#   deploy     sign, simulate and broadcast the three MsgAddPackage txs.
#   --check    no network at all: scratch copy, sed, full test suite
#              under the real namespace, prints the exact commands.
#   --simulate the real chain: signs the txs and simulates them to show
#              the gas estimate and fee, with -simulate only — nothing
#              is broadcast, nothing is spent, the working tree is
#              untouched (it works on a scratch copy). Gas wanted is
#              filled by the node's own simulation.
#
# Reality on Onyx (verified 2026-12-07; sources: misc/deployments/
# onyx.gno.land/gen-genesis.sh in the gno repo, contribs/gpao/README.md,
# and live RPC queries against the testnet):
#   chainid onyx-1; RPC https://rpc.onyx.testnets.gno.land:443; pages at
#   https://onyx.testnets.gno.land/r/<ns>/<realm>;
#   code_submission_policy=inert with the gpao approvals oracle as the
#   sole pkg_approvers entry (g1yaee4f2qt8yyzse54wq7r897ndupnvxcyl6adz),
#   so a MsgAddPackage parks until gpao enables it — see docs/DEPLOY.md
#   "Approval". The three packages are submitted in dependency order
#   (basketmath first); a package whose imports are still parked stays
#   pending until they go live.
set -euo pipefail

NS=${NS:?Set NS=<namespace> (your g1 address or registered username)}
FROM=${FROM:-}
MODE=deploy
case "${1:-}" in
--check)
	MODE=check
	FROM=${FROM:-dressrehearsal} # printed only, never run
	;;
--simulate)
	MODE=simulate
	;;
"") ;;
*)
	echo "usage: NS=<ns> FROM=<key> bash $0 [--check|--simulate]" >&2
	exit 2
	;;
esac
if [ "$MODE" != check ] && [ -z "$FROM" ]; then
	echo "deploy and simulate modes: set FROM=<gnokey key-name>" >&2
	exit 2
fi
case "$NS" in
changeme | */* | *" "*)
	echo "NS must be the bare namespace segment (no slashes/spaces), not the placeholder" >&2
	exit 2
	;;
esac

RPC=${RPC:-https://rpc.onyx.testnets.gno.land:443}
CHAINID=${CHAINID:-onyx-1}
WEB=${WEB:-https://onyx.testnets.gno.land}
FEE=${FEE:-1000000ugnot}
GASW=${GASW:-}

ROOT=$(cd "$(dirname "$0")" && pwd)
SRC=$ROOT
if [ "$MODE" != deploy ]; then
	SRC=$(mktemp -d)/maxxbaskets
	mkdir -p "$(dirname "$SRC")"
	cp -R "$ROOT" "$SRC"
	echo "scratch copy at $SRC (working tree untouched)"
fi

echo "== 1. namespace: changeme -> $NS"
# deploy.sh itself mentions the placeholder (this guard) and is not a
# package source, so it stays out of the rewrite.
grep -rl changeme "$SRC" --exclude-dir=.git --exclude=deploy.sh |
	xargs -r sed -i "s/changeme/$NS/g"
if grep -rq changeme "$SRC" --exclude-dir=.git --exclude=deploy.sh; then
	echo "failed: changeme still present" >&2
	exit 1
fi

echo "== 2. full test suite under the real namespace"
(cd "$SRC" && gno test ./...)

echo "== 3. gnokey addpkg commands ($MODE mode)"
# Broadcast flags (verified against this toolchain's gnokey maketx
# addpkg --help and its source, gno.land/pkg/keyscli/addpkg.go):
# -broadcast defaults to true; -simulate only signs, simulates and
# STOPS (dry run). gas-wanted 0 is rejected outright ("gas-wanted not
# specified") — there is NO auto-fill at the CLI level — so both
# executing modes pin GASW (default 5,000,000, the DEMO.md value).
# --gas-fee is a flat fee (ante.go deducts tx.Fee.GasFee as-is), not a
# price per gas.
if [ -z "$GASW" ]; then
	GASW=5000000
fi
for pkgpath in "gno.land/p/$NS/basketmath" "gno.land/r/$NS/mxstocks" "gno.land/r/$NS/baskets"; do
	# The disk layout never contains the namespace segment: the sed
	# rewrites file contents only. gno.land/p/<ns>/basketmath comes from
	# the directory p/basketmath (--pkgpath tells gnokey the real path).
	rel=${pkgpath#gno.land/}  # p/<ns>/basketmath
	rel=${rel/$NS\//}         # p/basketmath
	dir=$SRC/$rel
	if [ "$MODE" = simulate ]; then
		gnokey maketx addpkg "$FROM" --pkgpath "$pkgpath" --pkgdir "$dir" \
			${GASW:+--gas-wanted "$GASW"} --gas-fee "$FEE" \
			--chainid "$CHAINID" --remote "$RPC" --simulate only
	else
		run() {
			if [ "$MODE" = deploy ]; then
				"$@"
			else
				echo "  $*"
			fi
		}
		gw=()
		[ -n "$GASW" ] && gw=(--gas-wanted "$GASW")
		run gnokey maketx addpkg "$FROM" --pkgpath "$pkgpath" --pkgdir "$dir" \
			"${gw[@]}" --gas-fee "$FEE" --broadcast --chainid "$CHAINID" --remote "$RPC"
	fi
done

if [ "$MODE" = simulate ]; then
	cat <<EOF

simulate mode: nothing was broadcast. Review the gas estimate above;
when it looks sane, run a real deploy:
  NS=$NS FROM=$FROM bash deploy.sh
Then watch the approval (docs/DEPLOY.md "Approval"):
  gnokey query vm/qpkgmeta_json --data "gno.land/r/$NS/baskets" --remote "$RPC"
EOF
	exit 0
fi

cat <<EOF

== 4. once the packages land
  tokens page: $WEB/r/gno.land/r/$NS/mxstocks
  baskets home: $WEB/r/gno.land/r/$NS/baskets
  one basket:  $WEB/r/gno.land/r/$NS/baskets:<id>

Then walk DEMO.md: fund FROM, create the first basket, and run the
five acts. (gas-wanted must be explicit — the default here is 5,000,000
per tx; override with GASW=<n>. --gas-fee is a flat fee per tx: the
default 1000000ugnot is 1 GNOT.)
EOF
