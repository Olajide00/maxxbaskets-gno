# The five-act demo

This is the live version of `r/baskets/story_test.gno`: the same
"Magnificent Seven" basket, the same amounts, the same five acts, run on
the Onyx testnet by hand. Every expected value below is the exact value
the story test asserts; where a value depends on your account, it is
written as `<placeholder>`.

Two ways to run an act: in a terminal with `gnokey` (commands below), or
in a browser — every basket page carries ready-made `faucet`, `approve`,
`Deposit` and `Redeem` links with the exact amounts pre-filled, so each
act is a few clicks with a connected wallet (Adena is the wallet the
testnet pages recommend).

## Setup

| What | Value |
| --- | --- |
| Chain | Onyx testnet, chainid `onyx-1` |
| RPC | `https://rpc.onyx.testnets.gno.land:443` |
| Tokens page | `https://onyx.testnets.gno.land/r/$NS/mxstocks` |
| Baskets page | `https://onyx.testnets.gno.land/r/$NS/baskets` |
| Testnet GNOT | the faucet hub: <https://faucet.gno.land> |

Three funded accounts for the full cast — `alice-key`, `bob-key`,
`carol-key` (`gnokey add`, then faucet each) — or reuse one and skip the
conservation story. Then:

```sh
NS=<your-namespace>                 # deployed by deploy.sh
RPC=https://rpc.onyx.testnets.gno.land:443
VAULT=g1<the address the tokens page prints>   # the baskets vault
ID=1                               # the basket id CreateBasket returns (Act I)

call() { gnokey maketx call "$FROM" --pkgpath "gno.land/r/$NS/baskets" "$@" \
	--gas-wanted 60000000 --gas-fee 1000000ugnot --broadcast --chainid onyx-1 --remote "$RPC"; }
mx() { gnokey maketx call "$FROM" --pkgpath "gno.land/r/$NS/mxstocks" "$@" \
	--gas-wanted 20000000 --gas-fee 1000000ugnot --broadcast --chainid onyx-1 --remote "$RPC"; }
```

Amounts are raw integers with 6 decimals: 1 share and 1 mAAPL are both
`1000000`, 5 shares are `5000000`. Every page formats amounts the same
way.

`Deposit` and `DepositBest` take a final `maxFeeBps` argument — the
highest creator fee (in bps of the shares the deposit mints) the
depositor accepts. The deposit reverts when the basket's current fee is
above it, so a fee the creator raises after your quote cannot silently
take more shares. The acts below pass `0`: every basket here runs
fee-free — except the Encore, which passes the fee it just set.

## The mix

One whole share (per the story test; raw units in parentheses):

| mAAPL | mMSFT | mNVDA | mGOOGL | mAMZN | mMETA | mTSLA |
| --- | --- | --- | --- | --- | --- | --- |
| 50.000000 | 40.000000 | 60.000000 | 35.000000 | 45.000000 | 30.000000 | 25.000000 |

## Act I — the founder creates the basket

```sh
export FROM=alice-key
call --func CreateBasket \
	--args "Magnificent Seven" --args STORY \
	--args gno.land/r/$NS/mxstocks.mAAPL:50000000 \
	--args gno.land/r/$NS/mxstocks.mMSFT:40000000 \
	--args gno.land/r/$NS/mxstocks.mNVDA:60000000 \
	--args gno.land/r/$NS/mxstocks.mGOOGL:35000000 \
	--args gno.land/r/$NS/mxstocks.mAMZN:45000000 \
	--args gno.land/r/$NS/mxstocks.mMETA:30000000 \
	--args gno.land/r/$NS/mxstocks.mTSLA:25000000
```

**Expect**: CreateBasket returns the basket's id — `1` on a fresh realm,
a larger number if baskets already exist (set `ID` to whatever yours
returns; every command below uses `"$ID"`). The basket page
(`.../baskets:$ID`) shows "Magnificent Seven (STORY)", total shares
0.000000, empty tracked holdings, and a 1-share cost column equal to
the mix above.

## Act II — alice deposits the first 5 shares

Claim each symbol from the faucet and approve the vault for the exact
5-share pull (one faucet claim per symbol per address — the cooldown is
long, wait it out rather than retrying):

```sh
export FROM=alice-key
for s in mAAPL:250000000 mMSFT:200000000 mNVDA:300000000 \
	mGOOGL:175000000 mAMZN:225000000 mMETA:150000000 mTSLA:125000000; do
	mx --func Faucet --args "${s%%:*}"
	mx --func Approve --args "${s%%:*}" --args "$VAULT" --args "${s##*:}"
done
call --func Deposit --args "$ID" --args 5000000 --args 0
```

**Expect**: total shares 5.000000; tracked holdings mAAPL 250.000000,
mMSFT 200.000000, mNVDA 300.000000, mGOOGL 175.000000, mAMZN 225.000000,
mMETA 150.000000, mTSLA 125.000000; alice's share balance 5.000000 and
her allowances at exactly 0.

## Act III — bob deposits 3 more at the live price

```sh
export FROM=bob-key
for s in mAAPL:150000000 mMSFT:120000000 mNVDA:180000000 \
	mGOOGL:105000000 mAMZN:135000000 mMETA:90000000 mTSLA:75000000; do
	mx --func Faucet --args "${s%%:*}"
	mx --func Approve --args "${s%%:*}" --args "$VAULT" --args "${s##*:}"
done
call --func Deposit --args "$ID" --args 3000000 --args 0
```

**Expect**: total shares 8.000000; holdings grow by bob's exact 3-share
pull (mAAPL 400.000000, mMSFT 320.000000, mNVDA 480.000000,
mGOOGL 280.000000, mAMZN 360.000000, mMETA 240.000000,
mTSLA 200.000000); alice untouched.

## Act IV — the shares circulate as a GRC20 token

```sh
export FROM=alice-key
call --func ApproveShares --args "$ID" --args <bob-g1> --args 1500000
export FROM=bob-key
call --func TransferFromShares --args "$ID" --args <alice-g1> --args <bob-g1> --args 1000000
```

**Expect**: alice 4.000000 shares, bob 4.000000 shares, and bob's
remaining allowance over alice's shares 0.500000 — visible on the
basket page.

## Act V — redemption to exactly zero, then the rebirth

```sh
export FROM=bob-key
call --func Redeem --args "$ID" --args 1500000    # supply -> 6.500000
export FROM=alice-key
call --func Redeem --args "$ID" --args 4000000    # supply -> 2.500000
export FROM=bob-key
call --func Redeem --args "$ID" --args 2500000    # supply -> 0, holdings reset
```

**Expect** after each redemption, total shares 6.500000 → 2.500000 →
0.000000; after the last one the tracked holdings reset to 0.000000
across the board. Bob ends with 1000+units of each symbol net of his
faucet claim (mAAPL 1050.000000, mMSFT 1040.000000, mNVDA 1060.000000,
mGOOGL 1035.000000, mAMZN 1045.000000, mMETA 1030.000000,
mTSLA 1025.000000) and alice with 1000−units of each — check any
symbol on the tokens page after the rebirth below: alice + bob + carol
+ the vault hold exactly 3000.000000 of each symbol, the three faucet
claims.

The rebirth — carol deposits one share at the units-table price:

```sh
export FROM=carol-key
for s in mAAPL:50000000 mMSFT:40000000 mNVDA:60000000 \
	mGOOGL:35000000 mAMZN:45000000 mMETA:30000000 mTSLA:25000000; do
	mx --func Faucet --args "${s%%:*}"
	mx --func Approve --args "${s%%:*}" --args "$VAULT" --args "${s##*:}"
done
call --func Deposit --args "$ID" --args 1000000 --args 0
```

**Expect**: total shares 1.000000, holdings equal to the mix table, and
the 1-share cost column back at exactly the units-table price — the
oracle-free cycle restarts.

## Encore — a fee and a one-click deposit

The fund-manager features, same basket:

```sh
export FROM=alice-key
call --func SetDepositFee --args "$ID" --args 100   # 1% of every mint, in shares
export FROM=bob-key
call --func DepositBest --args "$ID" --args 100     # bob accepts the fee he saw
```

**Expect**: the basket page shows "Deposit fee 1.00%", bob's deposit
pulls exactly the same pro-rata mix as any deposit (the fee is settled
in shares and never touches the mix), and the creator's share balance
grows by the fee — fee shares are ordinary shares. `maxFeeBps` is
bob's guard: had the creator raised the fee above 100 between bob's
quote and this call, the deposit would have reverted with "exceeds
maxFeeBps" instead of paying the higher fee. The home page's
leaderboard ranks the newest 20 baskets by deposits taken and shows
the top 10, each with a supply-trend sparkline (`▁▂▄▆█`).

## The automated version

```sh
gno test -run TestFiveActStory ./r/baskets   # from the repo root,
                                             # gno toolchain on PATH
```

`--- PASS: TestFiveActStory` — and `gno test -v ./r/baskets` prints the
full run of every baskets test with the same expected values.

## Reality checks

- Onyx verifies an `MsgAddPackage` through its approvals oracle before
  it takes effect; until approval the packages will not appear on the
  pages even though the transactions were accepted.
- The faucet is per-address per-symbol; repeating an act with the same
  address waits out the cooldown rather than double-claiming.
