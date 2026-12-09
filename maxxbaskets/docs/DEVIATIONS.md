# Deviations from the original prompts

Prompt 0 rule 3: wherever a prompt conflicts with the real gno API, the real
API wins and the change is recorded here with the reason.

1. **grc20 package location and design** (affects Prompts 2, 3).
   Prompt 0 expected `gno.land/p/demo/tokens/grc20` with a classic
   ERC20-style interface. Reality (commit 4c8ca19): the package lives at
   `gno.land/p/nt/grc20/v0` and uses a Token + PrivateLedger + Teller design.
   Realms do not implement an interface; they create a token with
   `grc20.NewToken(name, symbol, decimals, id, cur)` and hold the returned
   `*PrivateLedger`. No change to our plans, but all signatures differ from
   the prompt's sketch.

2. **Registry location** (affects Prompts 2, 3, 6).
   The registry is `gno.land/r/nt/grc20reg/v0` (not `r/demo/defi/grc20reg`).
   `Register(cur realm, token *grc20.Token, slug string) string` is crossing;
   keys are `realmPath.symbol`, e.g. `gno.land/r/<ns>/mxstocks.MAAPL`.
   Verified deployed on Onyx 2026-12-07.

3. **`std` is now `chain`** (affects Prompts 2-6).
   Realms `import "chain"`: `chain.Emit(...)`, `chain.PackageAddress(...)`.
   `avl` and `ufmt` are no longer in the stdlib; they are packages at
   `gno.land/p/nt/avl/v0` and `gno.land/p/nt/ufmt/v0` (also deployed on
   Onyx). `math/bits` and `math/overflow` are stdlib and available —
   basketmath builds on `math/bits` (Mul64/Div64) as Prompt 1 anticipated.

4. **Approve flow** (affects Prompt 2 wording, not the plan).
   "Approve sets an allowance for the baskets realm" stays exactly as
   planned; mechanically it is `func Approve(cur realm, symbol string,
   spender address, amount int64)` in mxstocks that calls the token's
   ledger with owner = `cur.Previous().Address()` (the foo20 /
   grc20factory pattern). The baskets realm pulls with
   `grc20reg.MustGet(key).RealmTeller(0, cur).TransferFrom(0, cur, user,
   realmAddr, amount)` (the atomicswap pattern, documented as the supported
   route in grc20reg's own comments).

5. **Share tokens per basket** (affects Prompt 3, stretch goal).
   Straightforward: `grc20.NewToken(name, symbol, 6, nextShareTokenID.Next(),
   cur)` per basket + `grc20reg.Register(cross(cur), token, "")`, the
   grc20factory pattern. Share symbols must respect `MaxSymbolLen = 11` and
   `[A-Za-z0-9_-]`.

6. **Namespace placeholder style** (affects Prompt 1, 6).
   `<ADDR>` is not a valid import-path token, so the first attempt used the
   literal `CHANGEME`. `gno test` rejected it: a package path's user segment
   must start with a lowercase letter (`gnovm/pkg/gnolang/mempackage.go`,
   `Re_gnoUserPkgPath`), so the placeholder is the lowercase `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6`
   (e.g. `gno.land/p/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/basketmath`), replaced everywhere at deploy
   time with one `sed` (documented in the README). One occurrence per
   package's gnomod.toml plus import lines referencing it;
   `grep -r g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` must return nothing before deploy.

7. **Local test dependency resolution** (affects Prompts 2, 3, 5).
   No `gnowork.toml` deps-table for foreign roots: our workspace resolves
   our own packages; `gno.land/p/nt/*` imports resolve via the default RPC
   fetcher (`https://rpc.gno.land:443`) into the modcache, or are already in
   the workspace. Both the fetched (mainnet) and Onyx-deployed copies of the
   p/nt packages were spot-checked on 2026-12-07 to exist; a content diff of
   the exact files we depend on will be re-run at deploy time.

8. **No versioned `/v0` in our paths** (choice, recorded for reviewers).
   Prompt 1 specifies `p/<ADDR>/basketmath` without a version suffix, and
   that is what we ship. The gno examples' shared packages increasingly use
   `/v0` suffixes; personal realms (foo20) do not.

9. **MsgCall argument types** (affects Prompt 3's CreateBasket signature).
   The build plan sketched `CreateBasket(cur realm, name, symbol string,
   constituents []Constituent)`. The chain's MsgCall argument converter
   (`gno.land/pkg/sdk/vm/convert.go`, `convertArgToGno`) accepts only
   bool/string/int*/uint*/float* and byte-array/[]byte arguments; a struct
   or non-byte slice argument panics "unexpected type in contract arg",
   so such a function could never be called with gnokey. The real API
   wins: `CreateBasket(cur realm, name, symbol string,
   constituents ...string)`, each constituent a "tokenKey:units" string
   (variadic string elements pass the converter; ':' never appears in a
   registry key, so the split is unambiguous). The exported Constituent
   struct remains for in-realm use. Verified in source 2026-12-07.

10. **Aborts in tests do not roll back intermediate mutations** (affects
    Prompt 3's test design). On-chain, a failing MsgCall is cache-wrapped
    and fully reverted (tm2 baseapp), so a deposit that fails mid-pull
    moves nothing. Under `gno test`, `uassert.AbortsContains` catches the
    panic without a rollback: earlier mutations of the same call persist
    in the test machine. The all-or-nothing test therefore asserts the
    vault-side invariants (no shares minted, no tracked holdings/supply
    change) and documents the chain-level rollback instead of asserting
    user balances unchanged.

11. **Basket page URLs use the `:id` convention** (affects Prompt 4).
    The build plan's basket detail pages were "b/<id>" routes, the
    classic gnoweb subpath form (`/r/<realm>/b/1`). The current web
    clients and the canonical multi-page realm (`r/nt/commondao/v0`,
    same authors as the grc20 stack) use `/r/<realm>:<id>` — the first
    path segment after a colon — with `Render(path)` receiving `<id>`.
    MaxxBaskets follows the current convention: `Render("<id>")` serves
    the basket page and every link is built as
    `/r/<realmPath>:<id>` (see commondao's uri.gno and filetests).
    Verified in source 2026-12-07; confirm live on Onyx at Prompt 6.

12. **First-deposit minimum** (review item 1, 2026-12-07). The original
    plan had no floor on a fresh basket's first deposit. `Deposit` on a
    supply-0 basket now requires `amount >= MinBasketSupply` (one whole
    share), with a panic spelling the rule out: a dust-sized opening
    would leave the basket standing on a sub-share supply — the same
    dust dynamics the redemption floor guards against — and would make
    every later pro-rata deposit round against a tiny supply.
    `TestDepositFirstMinimum` covers the rule; `TestSupplyHistoryAndCap`
    was re-based (its dust deposits now follow a one-whole-share
    opening).

13. **Constituent cap** (review item 2, 2026-12-07). The original plan
    set no bound on a basket's constituents. `MaxConstituents = 8` now
    bounds `CreateBasket` (the demo universe has seven stock tokens;
    eight leaves room for one share-token constituent before the cap).
    `TestCreateBasketMaxConstituents` proves eight pass and nine abort.

14. **Effects before interactions in Deposit/Redeem** (review item 3,
    2026-12-07). The original flow pulled the mix (external teller
    calls) before minting/updating tracked state. Now every leg is
    pre-checked (balance and allowance, view-only reads) so a short leg
    aborts before anything moves, and the mints/burn plus the
    tracked-holdings update run before the external pulls/payouts. This
    also strengthens entry #10's harness caveat: a failing deposit no
    longer leaves intermediate token movements even under `gno test`;
    on-chain both orders are equivalent (the whole message reverts).
    All existing tests stayed green unchanged.

15. **Quote views** (review item 4, 2026-12-07). The original plan had
    no quote API. `QuoteDeposit(id, amount)` and `QuoteRedeem(id,
    shares)` return the exact per-constituent amounts a deposit /
    redemption would move right now (units table before the first
    deposit, live mix after), sharing the pricing core with the actions
    themselves (`depositAmountsFor`) so a quote can never drift from
    the real movement; `TestQuoteDepositRedeem` pins quote == actual
    movement.

16. **Bounded home page** (review item 5, 2026-12-07). The original
    plan said the home page lists every basket. It now lists the
    newest 20 only, with a "Showing the newest 20 of M baskets." line
    when truncated; `TestRenderHomeCapsBaskets` covers the cut with 25
    baskets.

17. **The deposit fee is the one slippage-relevant parameter, and
    `maxFeeBps` protects against it** (rewritten 2026-12-07, Prompt 8).
    The original build plan sketched deposit/redeem slippage parameters
    (AMM-style max-deviation bounds). An oracle-free in-kind vault has
    no quoted price to slip against: the deposit/redeem rate IS the
    exact pro-rata mix, and the only deviation in the mix itself is the
    ceil/floor rounding dust — at most one raw unit per constituent,
    always in the vault's favour, a property of the arithmetic rather
    than a tunable. What CAN move between a quote and the deposit that
    follows it is the creator's deposit fee (`SetDepositFee`): it
    changes how the mint is split while leaving the mix exact, so it is
    the vault's one slippage-relevant parameter. `Deposit` and
    `DepositBest` therefore take a `maxFeeBps` argument and revert with
    "deposit fee %d bps exceeds maxFeeBps %d" when the basket's current
    fee is above the accepted ceiling: a fee the creator raises after
    the depositor's quote cannot silently take more shares than were
    agreed. `TestDepositFeeSlippageGuard` covers both sides — the
    stale-quote revert (nothing moves) and the covered-fee success
    (ceiling exactly at, and above, the raised fee).

18. **SetDepositFee was not in the plan** (recorded 2026-12-07). The
    original build plan had no deposit fee. Prompt 7 added
    `SetDepositFee` (creator-only, 0..`MaxDepositFeeBps` bps, applies
    to future deposits only): the fee is settled in shares at mint
    time, rounded down, and never touches the tracked mix, so the
    oracle-free pricing is unchanged and fee shares are ordinary
    shares. It is also the parameter behind the slippage guard of #17.

19. **DepositBest was not in the plan** (recorded 2026-12-07). Prompt 7
    added the one-click deposit: instead of asking the user for an
    amount, `DepositBest` computes the exact largest deposit the
    caller's constituent balances allow (`basketmath.MaxDepositShares`,
    an exact per-constituent bound; the units table stands in for a
    fresh basket) and deposits it — only a short allowance can stop it.
    It takes the same `maxFeeBps` guard as `Deposit` (checked before
    any balance is read) and returns the shares minted net of the fee.

20. **Leaderboard window and row cap** (recorded 2026-12-07, Prompt 8).
    The home page's leaderboard originally ranked every basket that
    ever took a deposit. It is now built from the newest
    `maxHomeBaskets` (20) baskets only — the same window the basket
    list shows, read from a single `BasketIDs()` call, so the page
    stays bounded and long-dead baskets cannot sit at the top forever —
    and shows at most `maxLeaderboardRows` (10) rows, with a "Showing
    the top ..." line when truncated. `TestLeaderboardWindowAndRowCap`
    covers it with 25 baskets that all have deposits: the five old
    heavyweights stay off the page and only ten of the twenty window
    candidates rank.
