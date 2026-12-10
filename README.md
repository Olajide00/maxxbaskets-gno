# MaxxBaskets

Oracle-free index baskets on Gno: one share token represents a slice of
several GRC20 tokens held by a realm. Anyone can deposit the exact pro-rata
mix of tokens and receive basket shares, or burn shares and receive the mix
back. Every deposit and redemption is in kind, so the basket needs no price
oracle. The realm's own web pages show every basket, its live holdings and
ready-made transaction links, as with every Gno realm.

> Status: work in progress for the Gnome Tavern hackathon. Testnet only,
> mock tokens only, not audited. See `docs/` for the engineering notes.

## Try it in 2 minutes

Live on the Onyx testnet (chain `onyx-1`). You need the [Adena wallet](https://adena.app) with a little testnet GNOT from the [faucet](https://faucet.gno.land).

1. Open the first basket: https://onyx.testnets.gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets:1
2. Use the page's ready-made `faucet` links to get mock stock tokens (mAAPL, mMSFT, ...), then the `approve` links to let the vault pull them.
3. Click **Deposit** to put in one whole share's mix of the seven tokens and receive STORY shares.
4. Click **Redeem** to burn shares and get the exact tokens back. The Holdings table, Trend and Activity update on the same page.

Prefer the command line? See [DEMO.md](DEMO.md) for the five-act walkthrough.

## Credits

Built on the GRC20 token packages from the Gno standard library. Developed with AI coding assistance; the code was reviewed, and covered by 90 tests (`gno test ./...`).

## Layout

| Path | What it is |
| --- | --- |
| `p/basketmath/` | Pure pro-rata maths (rounding, minimum supply, 128-bit safe products). |
| `r/mxstocks/` | Seven mock stock GRC20 tokens (mAAPL … mTSLA) with a faucet. |
| `r/baskets/` | Basket registry: create, deposit, redeem, share transfers, Render pages. |
| `DEMO.md` | The five-act story as a live testnet demo: exact gnokey commands and expected values per act. |
| `deploy.sh` | Namespace rewrite + full-suite proof + Onyx submission in dependency order (`--check` no network; `--simulate` real chain, no broadcast). |
| `scripts/setup-wsl.sh` | One-shot toolchain installer for WSL2 (Go + pinned gno commit, low-memory build, idempotent). |
| `scripts/check-onyx-deps.sh` | Prints OK/MISSING for every external dependency path against the target chain. |
| `scripts/finalize-repo.sh` | Post-deploy: namespace rewrite repo-wide, full suite + lint, prints the git commands. |
| `docs/DEPLOY.md` | The linear deployment checklist for Onyx, the approvals-oracle facts, and the troubleshooting table. |
| `docs/gno-api-notes.md` | Exact signatures of every upstream API this project relies on. |
| `docs/DEVIATIONS.md` | Where reality differed from the original build plan, and why. |

## Rounding policy

Deposits round up (`ceil`), redemptions round down (`floor`): rounding always
favours the vault, so a deposit followed by a redemption of the same shares
can never return more of any token than was paid in. A redemption that would
leave the share supply strictly between zero and the minimum is rejected, and
a basket's first deposit must buy at least one whole share (`MinBasketSupply`)
— no basket ever opens on a dust supply.

## Deposit fees and one-click deposits

A basket's creator may set a deposit fee (`SetDepositFee`, creator-only,
up to 10% (`MaxDepositFeeBps` = 1000 bps), in basis points) — paid in
shares at mint time and rounded down, so the depositor never pays more
than the stated percentage and the tracked mix is never touched: a fee
cannot dilute or distort the oracle-free pricing. The fee is also the
one slippage-relevant parameter of the vault: `Deposit(cur, id, amount,
maxFeeBps)` and `DepositBest(cur, id, maxFeeBps)` revert when the
basket's current fee is above `maxFeeBps`, so a fee the creator raises
after the depositor's quote cannot take more shares than were accepted.
Fee shares are ordinary shares (hold, transfer, redeem). The home page
ranks the newest 20 baskets by deposits taken and shows the top 10,
each with a supply-trend sparkline; every basket page shows its own
trend.

`DepositBest(cur, id, maxFeeBps)` deposits exactly as many shares as
the caller's constituent balances allow: the bound is exact per
constituent (`min floor(balance*supply/holdings)`; the units table
stands in for a fresh basket), so a best deposit never fails on a
balance — only a short allowance can stop it, as with any deposit.

`QuoteDeposit(id, amount)` and `QuoteRedeem(id, shares)` return the
exact per-constituent amounts a deposit or a redemption would move
right now — the same numbers the actions move (units-table price
before the first deposit, live mix after), without moving anything.

## Web pages

The baskets realm serves two pages through gnoweb. The home page lists the
newest 20 baskets (each id links to its page, with a showing-count line when
the list is truncated), the deposit leaderboard — the newest 20 baskets
ranked by deposits taken, top 10 rows shown — with supply-trend
sparklines, and the recent vault activity. A basket's page
(`/r/gno.land/r/<ns>/baskets:1`) shows the share token, the live
holdings, what depositing exactly one whole share costs right now, the
events its actions emit, and the basket's own activity — plus ready-made
links: the mxstocks faucet and the exact vault approval per constituent,
deposit, redeem, and share transfers. The mxstocks realm has per-token
faucet, approve and transfer links. `DEMO.md` walks the same five-act
story on the live testnet, with the exact commands and expected values
per act.

## Live deployment

> Deployed on the Onyx testnet on 2026-12-09, under the namespace
> `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6`. All three packages are live.

| What | Link |
| --- | --- |
| Tokens realm (`mxstocks`) | `https://onyx.testnets.gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/mxstocks` |
| Baskets home (`baskets`) | `https://onyx.testnets.gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets` |
| First basket (example) | `https://onyx.testnets.gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets:1` |

The same three paths are browsable through gnoweb's package pages; chain
status (height, versions) is at <https://rpc.onyx.testnets.gno.land/status>,
and `gnokey query vm/qpkgmeta_json --data <pkgpath>` is the on-chain
pending/live indicator while the approvals oracle processes the submission.

## Honest limits

- Testnet demo, mock tokens only, not audited; the faucet has no
  global cap or payment, only a per-address per-symbol cooldown.
- Share supplies are not comparable across baskets: every basket has
  its own units table, so a "bigger" supply is not a "bigger" basket;
  the leaderboard ranks by deposits taken, not by value.
- A basket's first deposit must buy at least one whole share, and a
  basket may be created with at most `MaxConstituents` (8)
  constituents.
- Rounding always favours the vault; a deposit-redemption round trip
  can leave up to one raw unit per constituent inside the vault. There
  are no AMM-style slippage parameters: the deposit fee is the one
  slippage-relevant parameter, and `maxFeeBps` on `Deposit` /
  `DepositBest` protects against it moving after the quote — see
  `docs/DEVIATIONS.md` #17.
- Tokens sent directly to the vault realm (not through Deposit) are
  held but never tracked: they change no holdings, no price and no
  quote, and no redemption will pay them out.
- The pages are deliberately bounded: the home page lists the newest
  20 baskets, the activity feed keeps its newest 50 entries (25 rows
  shown per page), and each trend window keeps 16 points.
- Onyx gates package submissions behind an approvals oracle, so a
  fresh deployment appears on the pages only after approval.

## Testing

```
gno test ./...                # basketmath, mxstocks, baskets
gno lint ./...
```

Run both from the repo root with the `gno` toolchain on `PATH`.

`r/baskets/story_test.gno` walks the product's whole story in five acts —
creation, the first deposit, a second deposit at the live price, shares
circulating as a GRC20 token, redemption to exactly zero and the rebirth
deposit at the original units-table price — with exact expected values at
every step, including token conservation across the whole cast. The
Prompt 7 features carry their own suites: fee policy and share-split
accounting (`TestSetDepositFeePolicy`, `TestDepositFeeShares`), the
fee slippage guard (`TestDepositFeeSlippageGuard`), the
one-click deposit (`TestDepositBest`, `TestDepositBestWithFee`), and the
pages (`TestSparkline`, `TestSupplyHistoryAndCap`,
`TestLeaderboardRender`, `TestLeaderboardWindowAndRowCap`), with
`basketmath`'s `MulDivBps` and
`MaxDepositShares` tested exact, rejected on bad input, and randomized
(500 cases: a deposit at the bound never over-pulls).

## Deploying

Module and import paths contain the `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` placeholder namespace
(the user segment of a package path must start with a lowercase letter,
which is why the placeholder is not `CHANGEME`). `deploy.sh` replaces it
with your real namespace (a registered lowercase username or your g1
address), re-runs the full test suite under the real name, and submits
the three packages to the Onyx testnet in dependency order:

```
NS=<your-g1-address> FROM=<gnokey-key> bash deploy.sh    # deploy
NS=<anything> bash deploy.sh --check                     # dry run, no key
```

The manual equivalent of the rewrite:

```
grep -rl g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6 . --exclude-dir=.git --exclude=deploy.sh |
	xargs sed -i 's/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/<your-namespace>/g'
```

`grep -r g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` must find nothing but `deploy.sh` itself afterwards.

Onyx facts baked into the script: chainid `onyx-1`, RPC
`https://rpc.onyx.testnets.gno.land:443`, pages at
`https://onyx.testnets.gno.land/r/<ns>/<realm>`. Two
realities to expect: Onyx runs an approvals oracle on package
submission — a `MsgAddPackage` parks until an approver enables it, so
the packages appear on the pages only after approval — and deploying
under a registered username requires owning that name (g1-address
namespaces always work). Fund testnet accounts at the faucet hub,
<https://faucet.gno.land>.
