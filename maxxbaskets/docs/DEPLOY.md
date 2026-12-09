# Deploying MaxxBaskets to Onyx — from a fresh WSL to the first basket

A linear, copy-paste checklist for Windows + WSL2 (Ubuntu, ~4 GB RAM, normal
user account, no root required). Everything below was verified against the
toolchain built from the pinned commit (`4c8ca19`) on 2026-12-07 unless
marked otherwise. Where a command could not be run without a funded key, the
expected output is marked *not verified here*.

Run everything inside the repo root (the directory holding `gnowork.toml`).
After step 1, open a NEW terminal so the `~/.bashrc` exports are loaded — or
`source ~/.bashrc` once.

Security rules, repeated once and not negotiable:

- Never paste a recovery phrase, private key or token anywhere — not in a
  terminal chat, not on a website, not into a "validator" form. The phrase
  goes on paper, offline, once.
- `FROM=<key-name>` in every command below is the NAME of a key in your
  local keystore (`gnokey list`), never a key itself.
- A real faucet only ever wants your plain `g1…` address. Anything that
  asks you to "approve a spend" or paste a key is not the faucet; close it.

---

## 1. Install the toolchain

**Option A (recommended): build from source with `scripts/setup-wsl.sh`.**

```sh
bash scripts/setup-wsl.sh
```

Installs Go 1.25.9 (the version the pinned commit's `go.mod` requires) and
gnolang/gno at commit `4c8ca19` under `~/.local/maxx-toolchain`, builds
`gno` + `gnokey` with low-memory settings (`GOFLAGS=-p=2`, `GOMAXPROCS=2`,
`GOMEMLIMIT=2800MiB`, `CGO_ENABLED=0`), appends `GNOROOT` / `GNOHOME` /
`PATH` to `~/.bashrc`, and ends by running `gno version`, `gnokey --help`
and `gno test ./...` on this project. Verified end-to-end on a 4159 MiB /
0-swap machine: the build fits with no swap at all.

Re-running it is safe: every completed step is skipped.

**Option B: prebuilt bundle (no compile at all).**
Download `maxx-gno-bundle-linux-amd64.tar.gz` (41.8 MB; sha256
`8d7f80ee2e1fe2282e94e3bce9a33718dd964bf14e7d5e2f351a98351eedd325`), then:

```sh
mkdir -p ~/.local/gno-bundle
tar -xzf maxx-gno-bundle-linux-amd64.tar.gz -C ~/.local/gno-bundle --strip-components=1
source ~/.local/gno-bundle/env.sh     # sets GNOROOT, GNOHOME, PATH for this shell
echo 'source ~/.local/gno-bundle/env.sh' >> ~/.bashrc   # and every future shell
```

The bundle contains statically linked `gno` and `gnokey` plus the two source
trees GNOROOT needs (`gnovm/stdlibs` and `gnovm/tests/stdlibs` — the latter
carries the `testing` package `gno test` requires). Verified: `gno test
./...` and `gno lint ./...` both pass from the bundle alone. Dependencies
are still fetched from the RPC on first run, exactly as in option A.

Which one for 4 GB RAM? Option A is the recommendation: it is reproducible
from source and self-verifying, and the build is proven to fit (it passed on
4 GB with zero swap). Use option B if you want to skip the build entirely or
the build ever gets killed.

If the build is killed anyway (exit 137, "signal: killed"), raise WSL swap
on the WINDOWS side — see the header of `scripts/setup-wsl.sh`.

## 2. Create the key

```sh
gnokey add maxx
```

It asks for a passphrase (this encrypts the key ON DISK — it is not your
seed phrase) and then prints the key's address and its **recovery phrase**.

**Write the recovery phrase on paper, store it offline, never type it back
anywhere.** It is the only way to recover the key if this WSL install is
lost; there is no reset. If people can see your screen, add `--nobackup`
(the phrase is not printed — and cannot be recovered later, so only use it
when you are alone).

Show the address whenever you need it (never from memory, always from the
keystore):

```sh
gnokey list
# * maxx (local) - addr: g1... pub: gpub1..., path: <nil>
```

Copy the `g1…` address into a shell variable for the rest of this guide:

```sh
MYADDR=g1...   # from gnokey list
```

## 3. Fund the key

Go to <https://faucet.gno.land>, paste your `g1…` address, pick the Onyx
testnet, submit. Tokens arrive in seconds. The faucet is rate-limited per
address — wait out the cooldown if a re-request is rejected. The Onyx
genesis config labels its faucet a "captcha" dispensing account, so expect
to solve a captcha; the exact web UI could not be crawled from here (it is
a JS app), so treat any page that asks for a key or a spend approval as a
fake and close it.

Check the balance (empty string = not funded yet):

```sh
gnokey query bank/balances/$MYADDR --remote https://rpc.onyx.testnets.gno.land:443
# height: 0
# data: "999999783947000000ugnot"      <- an example: the faucet's own account
# data: ""                             <- your key before funding
```

Note an account does not "exist" on-chain until its first transaction; the
simulation in step 6 will say `account ... does not exist` until you fund it.

## 4. Check the chain before spending anything

**Chain version vs your toolchain.**

```sh
curl -s https://rpc.onyx.testnets.gno.land:443/status | grep -E '"network"|"build_version"'
gno version
```

Real output (2026-12-07): the chain runs `"network": "onyx-1"`,
`"build_version": "v1.8.1-rc.1"`, consensus `v1.0.0-rc.0`, ~1 block / 3 s.
Your `gno version` prints `develop` — the toolchain is built from the pinned
commit, not from a release tag, so the strings will never match exactly.
What matters: the same language-level compatibility that lets `gno test`
resolve the chain's deployed dependencies (step 5) also decides whether the
deployed package behaves the way your local tests did. If Onyx announces a
breaking release, re-pin `GNO_COMMIT` in `scripts/setup-wsl.sh` to the new
release's commit and rebuild before deploying.

**Dependencies on-chain.**

```sh
gno test ./...                      # warms the modcache (transitive closure)
bash scripts/check-onyx-deps.sh
```

Verified output (2026-12-07): `15 OK, 0 MISSING, 0 ERROR` — every external
import (p/moul, p/nt, p/onbloc, r/nt/grc20reg) is live on Onyx. The script
prints OK/MISSING per path and exits non-zero if anything is missing; do not
deploy until it is clean.

## 5. Simulate the deploy (nothing is broadcast, nothing is spent)

```sh
NS=$MYADDR FROM=maxx bash deploy.sh --simulate
```

This copies the tree to a scratch dir, rewrites `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` → `$NS`, re-runs
the full test suite under the real namespace, then signs and simulates each
of the three `MsgAddPackage` transactions with gnokey's `-simulate only`
(dry-run) mode and prints the gas estimate. Verified here up to the node
simulation step; with an unfunded key the node answers:

```
GAS WANTED: 5000000
GAS USED:   0
INFO:       suggested gas-wanted (gas used + 5%): 0
PKGPATH:    gno.land/p/<ns>/basketmath
--= Error =--
Data: std.UnknownAddressError{...} - account g1... does not exist
```

That error is the expected result for an unfunded key — the plumbing works;
fund the key (step 3) and the same command prints real `GAS USED` numbers
instead. Flag facts verified from this toolchain's gnokey source and help:
`--gas-wanted` is required (there is no CLI auto-fill), `--gas-fee` is a
flat fee (default `1000000ugnot` = 1 GNOT per tx), and `-simulate only`
never broadcasts.

## 6. Deploy

```sh
NS=$MYADDR FROM=maxx bash deploy.sh
```

Submits the three packages in dependency order (basketmath → mxstocks →
baskets), each as `gnokey maketx addpkg ... --gas-wanted 5000000
--gas-fee 1000000ugnot --broadcast --chainid onyx-1`. `deploy.sh --check`
is the same rehearsal with zero network calls.

## 7. Wait for approval — then verify

Onyx stores submitted packages **inert** until the approvals oracle enables
them (see the Approval section below). Watch your three packages:

```sh
for p in p/$MYADDR/basketmath r/$MYADDR/mxstocks r/$MYADDR/baskets; do
  gnokey query vm/qpkgmeta_json --data "gno.land/$p" \
    --remote https://rpc.onyx.testnets.gno.land:443
done
```

- `"status":"inert" ... "pending":true` — submitted, waiting to be enabled.
- `"status":"live"` — enabled; the package is importable and its pages work.
- `"status":"absent"` — not on chain at all (deploy did not land).

Also confirm the whole set with `vm/qfile` (lists files once live):

```sh
gnokey query vm/qfile --data "gno.land/r/$MYADDR/baskets" --remote https://rpc.onyx.testnets.gno.land:443
```

Then open the pages in a browser (they only work once `baskets` is live):

```
https://onyx.testnets.gno.land/r/<namespace>/mxstocks
https://onyx.testnets.gno.land/r/<namespace>/baskets
```

## 8. Create the first basket

Use the mix from `DEMO.md` ("The mix" table: 50/40/60/35/45/30/25 raw ×1e6
of mAAPL…mTSLA). Claim and approve each token for your own address first
(`mxstocks` faucet + approve), then:

```sh
NS=$MYADDR
gnokey maketx call maxx --pkgpath "gno.land/r/$NS/baskets" --func CreateBasket \
  --args "Magnificent Seven" --args STORY \
  --args "gno.land/r/$NS/mxstocks.mAAPL:50000000" \
  --args "gno.land/r/$NS/mxstocks.mMSFT:40000000" \
  --args "gno.land/r/$NS/mxstocks.mNVDA:60000000" \
  --args "gno.land/r/$NS/mxstocks.mGOOGL:35000000" \
  --args "gno.land/r/$NS/mxstocks.mAMZN:45000000" \
  --args "gno.land/r/$NS/mxstocks.mMETA:30000000" \
  --args "gno.land/r/$NS/mxstocks.mTSLA:25000000" \
  --gas-wanted 5000000 --gas-fee 1000000ugnot --broadcast \
  --chainid onyx-1 --remote https://rpc.onyx.testnets.gno.land:443
```

The command returns the basket id; open
`https://onyx.testnets.gno.land/r/$NS/baskets:<id>` and continue
with `DEMO.md` (every act's command carries `--args 0` as the `maxFeeBps`
fee guard — those baskets run fee-free).

## 9. Finalize the repo and push

```sh
NS=$MYADDR bash scripts/finalize-repo.sh
```

Replaces the `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` placeholder with your namespace across the repo
(the same sed `deploy.sh` uses), re-runs `gno test ./... && gno lint ./...`,
and prints the exact `git add` / `git commit` / `git push` commands. It
never runs git itself.

---

## Approval

Everything in this section is from the chain's own sources: the Onyx genesis
script `misc/deployments/onyx.gno.land/gen-genesis.sh`, the deployment README
next to it, the reference oracle `contribs/gpao/README.md`, the ADR
`gno.land/adr/pr5888_phase2_inert_packages.md`, and the VM keeper
(`gno.land/pkg/sdk/vm/keeper_inert.go`) in the gnolang/gno repo — plus live
RPC queries against Onyx on 2026-12-07.

**Policy.** Onyx runs `code_submission_policy = "inert"`. A post-genesis
`MsgAddPackage` from anyone is accepted but **stored inert**: not
typechecked, not executed, invisible to the normal package resolver
(`vm/qfile` answers "not available"). Nothing is executed at submission
time. (Genesis packages are exempt via the genesis replay; that does not
apply to a deploy like this one.)

**Who approves.** The chain param `pkg_approvers` lists the only addresses
allowed to send `MsgEnablePackage`. Onyx has exactly one:
`g1yaee4f2qt8yyzse54wq7r897ndupnvxcyl6adz` — the **gpao** approvals oracle
("gno package-approver oracle"), an unattended daemon run by the chain
operators, funded with 1,000,000 GNOT so it never needs a top-up. The
genesis script says explicitly to keep the list at that one key.

**How it works.** gpao watches every new block, extracts `MsgAddPackage`
transactions, runs the same typecheck + preprocess the chain would run —
under a wall-clock budget (`--verify-budget`, 10 s by default) — and if the
package passes, it signs and broadcasts `MsgEnablePackage`. The chain
re-runs the typecheck at enable time ("the oracle proposes, the chain
enforces"), so ill-typed code can never become callable, whatever the oracle
does. There is **no request form, no transaction, no fee** you can pay to
ask for approval: submission itself IS the request. The oracle pays the gas
for every enable out of its own funds.

**Namespace.** A `g1…`-address namespace does **not** avoid approval. The
inert policy applies to every post-genesis submission; the live `vm/qinertpaths`
query on Onyx returned 154 parked packages on 2026-12-07, most of them under
`g1…` namespaces. (What the address namespace does avoid is the separate
`r/sys/names` username-ownership requirement that a username namespace has.)

**Pending vs rejected vs live — what you can see.**

- `vm/qpkgmeta_json --data <pkgpath>` — the chain's own status:
  `"status":"inert","pending":true,"reason":"waiting for a package approver
  to enable it"`, plus the creator and submission height. Other reasons the
  chain reports: `"no package approvers are configured on this chain"`,
  `the chain no longer runs the "inert" code submission policy`, and the
  terminal one — a live private package at that path owned by someone else
  (only `MsgRejectPackage` then clears it). `"status":"live"` = enabled;
  `"status":"absent"` = nothing at that path.
- `vm/qinertpaths` — every currently parked path on the chain.
- The oracle's own verdicts (`rejected` / `pending` / `gave_up` / `blocked`
  / `approved`) exist only if its operator exposes the optional
  `--status-listen` endpoint. Whether Onyx's operator runs one publicly
  could **not** be confirmed from the chain's source or genesis config, and
  no public endpoint was found; treat "pending" from `qpkgmeta_json` as the
  ground truth the chain itself gives you.

**How long it takes.** There is no SLA. gpao polls every second and enables
a passing package within its budget in the normal case, but a package that
exceeds the verify budget, imports a package that is itself still parked, or
hits the oracle's retry caps can stay pending much longer. Observed on Onyx
2026-12-07: 154 packages parked, one of them (spot check) sitting since
block 197235 of ~1689000 — about 52 days at the observed 3 s block time.
What could **not** be confirmed: the current average approval latency on
Onyx and the oracle's live configuration (budgets and retry caps are
operator flags, not chain params). If yours stays pending for days,
re-check `qpkgmeta_json`, make sure every import is `live` (a parked import
holds the package back), and ask on the gno community channels — outside
this repo there is no documented way to nudge the oracle.

---

## If this goes wrong

| Symptom | Cause | Exact fix |
| --- | --- | --- |
| Build killed, exit 137 / `signal: killed` during `setup-wsl.sh` | Out of RAM (WSL swap too small) | Windows PowerShell: `wsl --shutdown`; edit `C:\Users\<you>\.wslconfig` → `[wsl2]` / `memory=3GB` / `swap=8GB`; reopen Ubuntu; re-run the script (finished steps are skipped) |
| `gno: command not found` in a new terminal | `~/.bashrc` block not loaded (option B) or terminal opened before install finished | `source ~/.bashrc`; for option B also `source ~/.local/gno-bundle/env.sh` |
| `account g1... does not exist` in `deploy.sh --simulate` or the deploy | The key was never funded (a key only exists on-chain after its first tx) | Fund at <https://faucet.gno.land> (step 3), confirm with `gnokey query bank/balances/$MYADDR ...` |
| `insufficient funds` at broadcast | Balance below the fee (flat 1 GNOT/tx) or the storage deposit | Faucet again (rate-limited: wait out the cooldown); raise `FEE=` only if you understand it is a flat per-tx fee |
| `namespace rejected` / deploy of a username fails with name-ownership error | Username namespaces require owning the name via `r/sys/names` | Use your bare `g1…` address as `NS` (always allowed) — that is why `NS=$MYADDR` above |
| `deploy.sh --simulate` prints `gas-wanted not specified` | Older deploy.sh without the default, or `GASW=0` exported | `unset GASW` and re-run (the script defaults to 5000000) |
| Package stuck `status":"inert","pending":true` | Normal until the gpao oracle enables it; can also mean a parked import holds it back, or the oracle refused it (over budget / failed its typecheck) | Check every import with `vm/qpkgmeta_json`; fix or wait; if days pass, ask on the gno community channels (see Approval) |
| `reason":"a live private package at this path was deployed by a different address ..."` | You are re-deploying over someone else's live package at the same path | Change the package path (new namespace) or reclaim the old path from the address you deployed it with |
| A `call` reverts in the demo (`--= Error =--` with `Msg Traces`) | The realm panicked; the trace names the guard | Read the message: `exceeds maxFeeBps` → re-quote, pass a higher `maxFeeBps`; `first deposit must be at least one whole share` → deposit ≥ 1000000; `insufficient balance`/`allowance` → faucet/approve again (cooldown is 500 blocks) |
| `check-onyx-deps.sh` prints MISSING | A dependency is not deployed on the chain you target | Do not deploy; either the RPC target is wrong (`REMOTE=`) or the import is unavailable on that chain |
| `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` still in the repo after finalize | A file was added after finalize | Re-run `NS=$MYADDR bash scripts/finalize-repo.sh`; deploy.sh's own guard intentionally keeps its `g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6` literal |
| `unknown import path testing` from a hand-rolled GNOROOT | The bundle/root is missing `gnovm/tests/stdlibs` (the `testing` package) | Use the shipped bundle (it includes it) or `scripts/setup-wsl.sh` |
