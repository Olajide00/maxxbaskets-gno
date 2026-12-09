# Gno API notes (MaxxBaskets)

Exact signatures found by reading the real sources in `github.com/gnolang/gno`
(commit `4c8ca19`, `master.1`, cloned 2026-12-07). Every signature below was
copied from the repo, not from memory. If code in this project disagrees with
this file, this file wins until the sources prove otherwise.

## 1. Toolchain

- Go `1.25.9` (repo `go.mod` requires `>= 1.25.9`; the original build
  used `1.25.14` — both satisfy the requirement). The `gno`, `gnokey`
  and `gnodev` binaries and all caches live outside the repo, under
  the workspace's `.toolchain/`.
- Built from the gno repo: `gno version` → `master.1+4c8ca19`,
  `gnokey version` → `master.1+4c8ca19`. `gno`, `gnokey`, `gnodev` installed
  via `make install` (targets `install.gnokey`, `install.gno`, `install.gnodev`).
- Environment: a small env script exports `GOROOT`, `GOPATH`, `GOCACHE`,
  `GOBIN`, `GNOHOME`, `PATH`. **Every gno/gnokey command must be run
  with those set.**
- `gno test` runs `*_test.gno` (same-package tests only, no `xxx_test`
  packages) and `*_filetest.gno` (golden tests). Package patterns work like
  Go: `gno test -v ./p/basketmath`, `gno test ./...` from the workspace root.
- `gno lint` exists (`gnovm/cmd/gno/lint.go`) — use in Prompt 5.
- `gnokey query vm/qfile --remote <rpc> --data "<pkgpath>"` lists a deployed
  package's files; same call with `"pkgpath/file.gno"` returns file contents.

## 2. Module / workspace layout

- `gnomod.toml` per package:
  ```toml
  module = "gno.land/p/nt/grc20/v0"
  gno = "0.9"
  ```
- `gnowork.toml` at the workspace root (may be an empty file — the gno repo's
  `examples/gnowork.toml` is 0 bytes). Root discovery walks up from the
  working dir until a `gnowork.toml` is found; dependency imports are then
  resolved by walking that workspace for packages, with an RPC fetch fallback.
- Fallback resolution: missing deps are fetched from `https://rpc.gno.land:443`
  (`rpcpkgfetcher`) into the modcache (`$GNOHOME/pkg/mod`). A `gno.land/*`
  import path maps to that RPC host by default.
- Verified deployed on **Onyx testnet** (`https://rpc.onyx.testnets.gno.land:443`,
  queried 2026-12-07 via `vm/qfile`): `gno.land/p/nt/grc20/v0`,
  `gno.land/r/nt/grc20reg/v0`, `gno.land/p/nt/avl/v0`,
  `gno.land/p/nt/ufmt/v0`, `gno.land/p/nt/seqid/v0`,
  `gno.land/p/nt/testutils/v0`, `gno.land/p/nt/uassert/v0`,
  `gno.land/p/nt/urequire/v0` — so realms importing these paths deploy and
  run on Onyx as-is. No vendoring needed.
- Examples convention: shared packages under versioned dirs (`.../v0`).
  MaxxBaskets follows the project's own paths (`p/CHANGEME/basketmath`, no
  `/v0`) per Prompt 1; the local module name must equal the deployed path,
  so `CHANGEME` is swapped for the real namespace at deploy time.

## 3. `chain` stdlib (the former `std` package)

`import "chain"` — sources in `gnovm/stdlibs/chain/`.

```go
func Emit(typ string, attrs ...string)          // key/value pairs after typ
func PackageAddress(pkgPath string) address      // a realm's derived address
func DerivePkgSubAddr(pkgpath, subpath string) address
func SplitPkgSubPath(p string) (host, subpath string, ok bool)
func PubKeyAddress(bech32PubKey string) (address, error)
func NewCoin(denom string, amount int64) Coin
func NewCoins(coins ...Coin) Coins
// Coin: Denom string, Amount int64; methods String, IsGTE, IsLT, IsEqual, Add, Sub,
// IsPositive, IsNegative, IsZero. Coins: sortAndJoin, String, AmountOf, Add, IsZero.
```

- `chain/runtime`: `Realm` type used by testing helpers; `realm` values have
  `.Address()`, `.PkgPath()`, `.IsCurrent()`, `.Previous()`, `.IsUserCall()`.
- `chain/banker` (banker.NewBanker(banker.BankerTypeRealmSend, cur),
  SendCoins) and `chain/runtime/unsafe` (`unsafe.OriginSend()`) for native
  GNOT — **not needed** for MaxxBaskets MVP (tokens only, no oracle, no gas
  handling in realm code).
- Events: `chain.Emit("Deposit", "basket", "3", "shares", "1000000", ...)` —
  every attr is a string; keys and values alternate.

## 4. `gno.land/p/nt/grc20/v0` (GRC20 token standard, new teller design)

Sources: `examples/gno.land/p/nt/grc20/v0/{token,types,tellers}.gno`.

```go
func NewToken(name, symbol string, decimals int, id seqid.ID, rlm realm) (*Token, *PrivateLedger)
```

- `rlm` must be the caller's own live `cur` (`rlm.IsCurrent()` asserted; a
  stale/foreign realm panics `ErrSpoofedRealm`).
- `Token.ID()` = `rlm.PkgPath() + "." + symbol + "." + id.String()`;
  `origRealm` (from `rlm.PkgPath()`, subpath stripped) is unforgeable.
- A realm creating multiple tokens keeps one persistent `var nextID seqid.ID`
  and passes `nextID.Next()`; a single-token realm passes `0`.
- Emits `NewToken` event.

Token (read side, safe to expose):

```go
func (tok Token) GetName() string
func (tok Token) GetSymbol() string
func (tok Token) GetDecimals() int
func (tok *Token) ID() string
func (tok Token) TotalSupply() int64
func (tok Token) KnownAccounts() int
func (tok Token) HasAddr(addr address) bool
func (tok Token) BalanceOf(addr address) int64
func (tok Token) Allowance(owner, spender address) int64
func (tok Token) RenderHome() string
```

PrivateLedger (write side; only the creating realm holds it):

```go
func (led *PrivateLedger) Mint(addr address, amount int64) error
func (led *PrivateLedger) Burn(addr address, amount int64) error
func (led *PrivateLedger) Transfer(from, to address, amount int64) error
func (led *PrivateLedger) TransferFrom(owner, spender, to address, amount int64) error
func (led *PrivateLedger) Approve(owner, spender address, amount int64) error
func (led *PrivateLedger) SpendAllowance(owner, spender address, amount int64) error
```

Tellers (capability handles; first `_ int` keeps them plain methods):

```go
func (led *PrivateLedger) CallerTeller() Teller           // acts as rlm.Previous(); homeGuard: only works inside the token's own realm
func (led *PrivateLedger) ImpersonateTeller(addr address) Teller
func (tok *Token) RealmTeller(_ int, rlm realm) Teller    // frozen to the calling realm's address; IsCurrent-asserted — THE way a foreign realm moves funds with an allowance
func (tok *Token) RealmSubTeller(_ int, rlm realm, slug string) Teller
func (tok *Token) ReadonlyTeller() Teller                 // panics on writes (ErrReadonly)
func IsCanonicalTeller(t Teller) bool
```

```go
type Teller interface {
    GetName() string
    GetSymbol() string
    GetDecimals() int
    TotalSupply() int64
    BalanceOf(account address) int64
    Allowance(owner, spender address) int64
    Transfer(_ int, rlm realm, to address, amount int64) error
    Approve(_ int, rlm realm, spender address, amount int64) error
    TransferFrom(_ int, rlm realm, from, to address, amount int64) error
}
```

Limits / errors:

```go
const (
    MaxNameLen   = 64  // name: any UTF-8 except control chars
    MaxSymbolLen = 11  // symbol: [A-Za-z0-9_-] only
    MaxDecimals  = 18
)
// events: "NewToken", "Mint", "Burn", "Transfer", "Approval"
// errors: ErrInsufficientBalance, ErrInsufficientAllowance, ErrInvalidAddress,
// ErrCannotTransferToSelf, ErrReadonly, ErrRestrictedTokenOwner, ErrMintOverflow,
// ErrInvalidAmount, ErrSpoofedRealm, ErrForeignCallerTeller, ErrNotRealm,
// ErrInvalidName, ErrInvalidSymbol, ErrInvalidDecimals
```

## 5. `gno.land/r/nt/grc20reg/v0` (token registry realm)

```go
func Register(cur realm, token *grc20.Token, slug string) string // crossing; only the token's own realm may register; slug is display metadata
func Get(key string) *grc20.Token     // nil if unknown
func MustGet(key string) *grc20.Token // panics "unknown token: <key>"
```

- Registry key ("fqname") = `rlmPath + "." + symbol`, e.g.
  `gno.land/r/demo/defi/foo20.FOO`. One token per realm+symbol
  (`token already registered` panic on overwrite). `token.ID()` must extend
  the key (`key + "." + <seqid>`).
- Non-crossing write wrappers (realm-only; `MsgCall` cannot build a realm
  argument, users cannot reach them) act **as the calling realm**:
  `Transfer/Approve/TransferFrom(_ int, rlm realm, tokenKey string, ...)`.
- Supported flow for a realm that must move a *user's* tokens (this is
  exactly MaxxBaskets' pull mechanism): the user approves the consuming
  realm through the **token realm's own entry point**, then the consumer does
  `grc20reg.MustGet(key).RealmTeller(0, cur).TransferFrom(0, cur, user, realmAddr, amount)`.

## 6. Crossing rules (exact, from the sources)

- Crossing function: first parameter named `cur` of type `realm`, e.g.
  `func Faucet(cur realm, symbol string)`. When called cross-realm, the callee
  mints a fresh `cur` bound to itself; the immediate caller is
  `cur.Previous()`, and `cur.Previous().Address()` is who to treat as actor.
  Call syntax from the caller's frame: `mxstocks.Faucet(cross(cur), "mAAPL")`.
- Non-crossing realm-borrowing: first parameters `(_ int, rlm realm, ...)`
  (a first-position realm param must be named `cur`, making the function
  crossing). `rlm` stays the caller's live frame; used by grc20reg wrappers
  and `Token.RealmTeller`.
- Realm init: `func init(cur realm)` (foo20 creates + registers its token
  there).
- `cur.Address()` = the current realm's own address;
  `cur.Previous().IsUserCall()` distinguishes direct user calls.

## 7. `gno.land/p/nt/avl/v0` (ordered tree; stdlib-style)

```go
func NewTree() *Tree
func (tree *Tree) Size() int
func (tree *Tree) Has(key string) bool
func (tree *Tree) Get(key string) any            // nil if missing
func (tree *Tree) GetByIndex(index int) (key string, value any)
func (tree *Tree) Set(key string, value any) (updated bool)
func (tree *Tree) Remove(key string) (value any, removed bool)
func (tree *Tree) Iterate(start, end string, cb IterCbFn) bool
func (tree *Tree) ReverseIterate(start, end string, cb IterCbFn) bool
func (tree *Tree) IterateByOffset(offset int, count int, cb IterCbFn) bool
func (tree *Tree) ReverseIterateByOffset(offset int, count int, cb IterCbFn) bool
// IterCbFn = func(key string, value any) bool; cb returning true STOPS iteration.
```

## 8. `gno.land/p/nt/seqid/v0`

```go
type ID uint64
func (i *ID) Next() ID            // panics on overflow
func (i *ID) TryNext() (ID, bool)
func (i ID) Binary() string       // 8-byte big-endian AVL key
func (i ID) String() string       // cford32 compact, order-preserving AVL key
func FromBinary(b string) (ID, bool)
func FromString(b string) (ID, error)
```

## 9. `gno.land/p/nt/ufmt/v0`

```go
func Sprint(a ...any) string
func Sprintf(format string, a ...any) string
func Fprintf(w io.Writer, format string, a ...any) (n int, err error)
```

(No `Printf` — realms build strings.)

## 10. Testing (test stdlib, `import "testing"`)

Sources: `gnovm/tests/stdlibs/testing/`. Plain package tests:
`func TestFoo(t *testing.T)`. Realm tests take `cur` too:
`func TestBar(cur realm, t *testing.T)` (cur first, t second).

`*testing.T`: `Error(args...)`, `Errorf(format, ...)`, `Fail()`, `FailNow()`,
`Failed()`, `Fatal(args...)`, `Fatalf(format, ...)`, `Log`, `Logf`, `Name()`,
`Parallel()`, `Run(name, f) bool` (subtests), `Skip`, `SkipNow`, `Skipped()`.

Helpers (exact):

```go
func SetRealm(rlm runtime.Realm)
func NewUserRealm(user address) runtime.Realm
func NewCodeRealm(pkgPath string) runtime.Realm  // panics if pkgPath is not a realm path (r/...)
func SetOriginCaller(origCaller address)         // also sets CurrentRealm = user realm of origCaller
func SetOriginSend(send chain.Coins)
func SetOriginSpend(spend chain.Coins)
func SetHeight(height int64)
func SkipHeights(count int64)                    // block time advances 5s per height
func IssueCoins(addr address, coins chain.Coins)
func GetContext() Context / SetContext(ctx Context)
func MakeRealm(addr address, pkgPath string, prev realm) realm
func OriginRealm() realm
```

Assertion packages (both deployed on Onyx):
`gno.land/p/nt/uassert/v0` — `NoError, Error, ErrorContains, ErrorIs, True,
False, Equal, NotEqual, AbortsWithMessage(t, rlm, msg, f), AbortsContains(t,
rlm, substr, f), NotAborts, PanicsWithMessage, PanicsContains`;
`gno.land/p/nt/urequire/v0` — same names, fail-fast;
`gno.land/p/nt/testutils/v0` — `TestAddress(name string) address`.

basketmath is a pure package: its tests use plain `t.Errorf` and no helpers,
so it stays dependency-free.

## 11. Filetests (`*_filetest.gno`)

- `package main`, directives as comments: `// PKGPATH:`, `// SEND:`
  (e.g. `1000000ugnot`), `// MAXALLOC:`; golden output after `// Output:`
  and expected failures after `// Error:`. Use `func init(cur realm)` for
  setup and `func main(cur realm)` for the act; call targets with
  `pkg.Fn(cross(cur), ...)`.

## 12. Render toolkit (all deployed on Onyx)

- Router (`gno.land/p/nt/mux/v0`): `mux.NewRouter()`,
  `router.HandleFunc("", h)`, `router.HandleFunc("{symbol}", h)`,
  `router.Render(path)`; handlers `func(res *mux.ResponseWriter, req
  *mux.Request)`; `req.Path`, `req.RawPath`, `req.GetVar("symbol")`.
- Markdown (`gno.land/p/moul/md/v0`): `md.H1`, `md.Bold`, `md.Link(text,
  href)`, `md.EscapeText`, `md.BulletItem`, `md.Paragraph`.
- Pagination (`gno.land/p/nt/avl/pager/v0` + `rotree/v0`):
  `pager := pager.NewPager(rotree.Wrap(tree, nil), 10, false)`,
  `pager.MustGetPageByPath(req.RawPath)`, `page.Items`, `page.TotalItems`,
  `page.PageNumber`, `page.TotalPages`, `page.Picker(path)`.
- Simple alternative (foo20 style): `strings.Split(path, "/")` + switch —
  fine for MaxxBaskets' three routes.

## 13. Reference realms to copy patterns from

- `examples/gno.land/r/demo/defi/foo20/foo20.gno` — token realm with user
  entry points (`Transfer/Approve/TransferFrom/Faucet` crossing functions,
  `cur.Previous().Address()` as actor), `init(cur realm)` creating +
  registering the token, simple Render.
- `examples/gno.land/r/demo/defi/atomicswap/atomicswap.gno` — consumer
  realm pulling a user's registered token via allowance:
  `token.Allowance(sender, curAddr)` then
  `token.RealmTeller(0, cur).TransferFrom(0, cur, sender, curAddr, amount)`;
  sending tokens out with the same teller's `.Transfer(0, cur, to, amount)`;
  `avl.Tree` state + Render loop with `ReverseIterateByOffset`.
- `examples/gno.land/r/demo/defi/grc20factory/grc20factory.gno` — realm
  creating many tokens (`nextTokenID seqid.ID`, `NewToken(...,
  nextTokenID.Next(), cur)`), per-symbol user entry points via
  `ImpersonateTeller(cur.Previous().Address())`, mux Render.
- `examples/gno.land/r/nt/grc20reg/v0/grc20reg_test.gno` — realm test style:
  `testing.SetRealm(testing.NewCodeRealm("gno.land/r/demo/x"))`,
  `testutils.TestAddress("alice")`, `chain.PackageAddress(path)`,
  `urequire.AbortsContains(t, cur, "msg", func(){...})`.

## 14. Dependency consistency (cache vs repo vs Onyx)

`gno test` fetches missing `gno.land/*` deps from `https://rpc.gno.land:443`
(mainnet) into the modcache (`$GNOHOME/pkg/mod`).
The dependency-consistency check (done once per prompt round while
building this project) diffs every cached dependency file against (a)
the gno repo sources and (b) the Onyx-deployed content via
`gnokey query vm/qfile`. Result 2026-12-07, 55 files checked:

- **Onyx vs local cache: 53/55 byte-identical.** The 2 diffs
  (`grc20/v0/token.gno`, `grc20/v0/tellers.gno`) are doc comments only.
- **Onyx vs repo master: identical** for both of those files — Onyx runs
  the repo-master grc20; the mainnet cache differs from it only in
  comments.
- Repo master vs mainnet: 13 files differ (grc20, grc20reg, sanitize,
  onbloc/diff, avl filetests) — mainnet trails master; `grc20reg.gno` on
  Onyx equals the cached mainnet copy, and our code compiles and passes
  against it.

Conclusion: local tests run the same dependency behavior that the deployed
realm will execute on Onyx. Re-run the dependency-consistency check before
deploying.
Note: `gno fmt <dir>` prints all package files concatenated; use
`gno fmt <file>` per file to compare formatting.

## 15. Deploy facts (verify again at Prompt 6)

- Hackathon: Gnome Tavern on DoraHacks, deadline 2026-12-17 17:00 UTC-8 =
  2026-12-18 01:00 UTC = 02:00 Lagos. Judging: technical quality 40%,
  user appeal 20%, creativity 20%, docs and demo 20%. $40,000 in GNOT.
  Required per the official page: working testnet deployment link (gnoweb
  URL of the realm), public code repository, genuine Gno component, README.
- Onyx RPC: `https://rpc.onyx.testnets.gno.land:443` (chain id expected
  `onyx-1` — confirm with `gnokey query status` or the chain's docs at
  deploy time). Faucet: `https://faucet.gno.land` (from the hackathon page).
- Personal namespace: realms deploy under `gno.land/r/<g1addr>/...` — the
  `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` module placeholder is replaced with the real namespace at
  deploy time (single `sed`, documented in the README).

## 16. txlink and sanitize (added in Prompt 4)

Both verified deployed on Onyx 2026-12-07 (`vm/qfile` on
rpc.onyx.testnets.gno.land); sources read in the gno repo clone.

- `gno.land/p/moul/txlink/v0` — ready-made gnoweb call links.
  `txlink.Realm(pkgPath string).Call(fn string, args ...string) string`
  with key/value pairs; returns `<rel>$help&func=fn&k=v...` where `<rel>`
  is TrimPrefix(pkgPath, ChainDomain()) (e.g. `/r/ns/realm`). Query keys
  are url.Values-encoded (sorted alphabetically); empty values are fine
  (the form field stays blank for the user to fill). Keys starting with
  "." are reserved (`.send`). Do not prefix-encode args yourself.
- `gno.land/p/nt/markdown/sanitize/v0` — escape user-controlled text.
  `sanitize.InlineText(s)` for headings/inline text (escapes markdown
  inline structure: brackets, emphasis, links...); `sanitize.TableCell(s)`
  = InlineText plus tab folding and `\|` escaping so content cannot end
  a table cell early. Basket names and any path fragment rendered into
  a page MUST go through these (the share symbol is already constrained
  to `[A-Za-z0-9_-]{1,11}` by grc20 itself).

## 17. Dependency-consistency verdict, 2026-12-07 (Prompt 5)

The dependency-consistency check after the Prompt 4 additions (txlink,
sanitize): 57 files checked, **2 Onyx diffs, 0 missing**, 13 repo diffs.
Verdict:

- ONYX-DIFF (what matters for deploy): `p/nt/grc20/v0/token.gno` and
  `tellers.gno`. Full diff reviewed line by line: **comment-only**
  (doc text about realm.Sub subpath handling). Zero code, signature or
  constant changes. Local tests therefore exercised Onyx's exact grc20
  semantics; every other dependency is byte-identical on Onyx.
- REPO-DIFF (informational): the gno repo clone is NEWER than the
  deployed packages — grc20reg's repo copy is a future rewrite (avl/
  pager, mux) not deployed anywhere yet, onbloc/diff only renames
  `old/new` params to `oldStr/newStr`, sanitize's diff is comment-only.
  Consequence: when reading the repo as documentation, trust the
  DEPLOYED signatures (the modcache copies this project compiled
  against), not the newer repo code.
- Re-run the check at Prompt 6; re-review any ONYX-DIFF the same way
  before deploying (comment-only = fine, anything else = investigate).
