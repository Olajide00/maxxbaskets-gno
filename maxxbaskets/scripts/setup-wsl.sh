#!/usr/bin/env bash
# setup-wsl.sh — one-shot gno toolchain installer for the MaxxBaskets
# project, written for WSL2 Ubuntu with ~4 GB RAM and a normal (non-root)
# user account. Nothing here needs sudo: Go, the gno sources and the
# built binaries all live under $HOME/.local.
#
# What it does (each step skipped when already done — safe to re-run):
#   1. installs the Go version the pinned gno commit requires (1.25.9,
#      the `go` directive of the repo's go.mod) into ~/.local;
#   2. downloads gnolang/gno at the pinned commit 4c8ca19 (the commit
#      docs/gno-api-notes.md pins) and unpacks it;
#   3. builds `gno` and `gnokey` with low-memory settings
#      (GOFLAGS=-p=2 limits go build to 2 parallel compiles; GOMEMLIMIT
#      tells the Go runtime to stay under ~2.8 GiB; CGO_ENABLED=0 keeps
#      the binaries static);
#   4. appends GNOROOT / GNOHOME / PATH to your ~/.bashrc (marked block,
#      never duplicated);
#   5. ends by running `gno version`, `gnokey --help` and `gno test ./...`
#      on this project.
#
# If the BUILD IS KILLED (exit status 137, "signal: killed", or the
# compiler suddenly vanishes): WSL2 default swap is often small. Raise it
# on the WINDOWS side, not inside Ubuntu — create or edit
# C:\Users\<you>\.wslconfig with:
#
#     [wsl2]
#     memory=3GB
#     swap=8GB
#
# then run `wsl --shutdown` in Windows PowerShell and reopen Ubuntu.
# Swap lives on the Windows disk (C:\Users\<you>\AppData\Local\Temp\swap.vhdx
# by default), so it does not eat the VM's 4 GB. Check yours with
# `free -h` (the Swap line) — you want at least 4 GB of swap for the
# gno build; 8 GB is comfortable. Re-run this script afterwards: every
# completed step is skipped.
#
# Usage:
#   bash scripts/setup-wsl.sh
#
# Optional environment overrides (rarely needed):
#   MAXX_TC=<dir>    toolchain root          (default ~/.local/maxx-toolchain)
#   MAXX_SKIP_ENV=1  do not touch ~/.bashrc
set -euo pipefail

GNO_COMMIT=4c8ca19 # the commit docs/gno-api-notes.md pins
GO_VERSION=1.25.9  # the `go` directive of that commit's go.mod

TC_ROOT=${MAXX_TC:-$HOME/.local/maxx-toolchain}
GO_ROOT="$TC_ROOT/go"
SRC_ROOT="$TC_ROOT/gno-src"
BIN="$TC_ROOT/bin"
GNOHOME=${GNOHOME:-$HOME/.gno}

# Low-memory build settings: -p=2 halves the peak (each parallel compile
# is a separate process holding its own type graphs); GOMEMLIMIT makes
# the Go runtime GC harder instead of growing; GOGC=40 compounds that.
# GOTOOLCHAIN=local forbids surprise toolchain downloads.
export GOROOT="$GO_ROOT"
export PATH="$GO_ROOT/bin:$BIN:$PATH"
export GOPATH="$TC_ROOT/gopath"
export GOCACHE="$TC_ROOT/gocache"
export GOFLAGS="-p=2"
export GOMAXPROCS=2
export GOMEMLIMIT=2800MiB
export GOGC=40
export GOTOOLCHAIN=local
export CGO_ENABLED=0

say() { printf '\n== %s\n' "$*"; }

need_tool() {
	command -v "$1" >/dev/null 2>&1 || {
		echo "missing tool: $1 (install with: sudo apt install $2)" >&2
		exit 2
	}
}
need_tool curl curl
need_tool tar tar
need_tool python3 python3

# ---- 0. memory sanity note -------------------------------------------------
if [ -f /proc/meminfo ]; then
	total=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
	swap=$(awk '/SwapTotal/ {print int($2/1024)}' /proc/meminfo)
	say "memory check: ${total} MiB RAM, ${swap} MiB swap"
	if [ "$total" -lt 5000 ] && [ "$swap" -lt 4000 ]; then
		echo "   WARNING: under 4 GB swap on a small-RAM machine risks a"
		echo "   killed build (exit 137). See the .wslconfig note in the"
		echo "   header of this script before continuing."
	fi
fi

mkdir -p "$TC_ROOT" "$BIN" "$GOPATH" "$GOCACHE" "$GNOHOME"

# ---- 1. Go -----------------------------------------------------------------
say "step 1: Go $GO_VERSION at $GO_ROOT"
go_ok() {
	[ -x "$GO_ROOT/bin/go" ] && "$GO_ROOT/bin/go" version | grep -q "go$GO_VERSION"
}
if go_ok; then
	echo "already installed: $("$GO_ROOT/bin/go" version)"
else
	curl -sL --max-time 600 -o "$TC_ROOT/go.tgz" \
		"https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz"
	rm -rf "$GO_ROOT"
	tar -C "$TC_ROOT" -xzf "$TC_ROOT/go.tgz"
	rm -f "$TC_ROOT/go.tgz"
	echo "installed: $("$GO_ROOT/bin/go" version)"
fi

# ---- 2. gno sources at the pinned commit -----------------------------------
say "step 2: gnolang/gno at commit $GNO_COMMIT -> $SRC_ROOT"
if [ -f "$SRC_ROOT/.gnocommit" ] && grep -q "^$GNO_COMMIT$" "$SRC_ROOT/.gnocommit"; then
	echo "already unpacked ($SRC_ROOT/.gnocommit matches)"
else
	rm -rf "$SRC_ROOT"
	mkdir -p "$SRC_ROOT"
	curl -sL --max-time 900 -o "$TC_ROOT/gno.tgz" \
		"https://codeload.github.com/gnolang/gno/tar.gz/$GNO_COMMIT"
	tar -C "$SRC_ROOT" --strip-components=1 -xzf "$TC_ROOT/gno.tgz"
	rm -f "$TC_ROOT/gno.tgz"
	printf '%s\n' "$GNO_COMMIT" > "$SRC_ROOT/.gnocommit"
	echo "unpacked; recorded commit in $SRC_ROOT/.gnocommit"
fi

# ---- 3. build gno and gnokey ------------------------------------------------
say "step 3: build gno and gnokey (low-memory: GOFLAGS=-p=2 GOMAXPROCS=2)"
build_one() { # $1 = package dir relative to repo root, $2 = binary name
	# Idempotency rule: the pinned commit never changes, so an existing
	# binary is up to date. Delete $BIN/$2 to force a rebuild.
	if [ -x "$BIN/$2" ]; then
		echo "$2: already built ($BIN/$2)"
	else
		echo "building $2 ..."
		(cd "$SRC_ROOT" && go build -trimpath -o "$BIN/$2" "./$1") ||
			{
				echo "BUILD OF $2 FAILED." >&2
				echo "If it was killed (exit 137 / signal: killed), raise WSL swap:" >&2
				echo "  Windows PowerShell:  wsl --shutdown" >&2
				echo '  Edit C:\Users\<you>\.wslconfig ->  [wsl2]  swap=8GB' >&2
				echo "  Reopen Ubuntu and re-run this script." >&2
				exit 1
			}
	fi
}
build_one "gnovm/cmd/gno" "gno"
build_one "gno.land/cmd/gnokey" "gnokey"

# ---- 4. environment in ~/.bashrc -------------------------------------------
say "step 4: environment"
if [ "${MAXX_SKIP_ENV:-0}" = 1 ]; then
	echo "MAXX_SKIP_ENV=1 — leaving ~/.bashrc alone. Export by hand:"
	echo "  export GNOROOT=$SRC_ROOT"
	echo "  export GNOHOME=$GNOHOME"
	echo "  export PATH=\"$BIN:\$PATH\""
else
	MARK="# --- maxxbaskets gno toolchain (added by scripts/setup-wsl.sh) ---"
	if [ -f "$HOME/.bashrc" ] && grep -qF "$MARK" "$HOME/.bashrc"; then
		echo "~/.bashrc already carries the toolchain block"
	else
		cat >> "$HOME/.bashrc" <<EOF

$MARK
export GNOROOT="$SRC_ROOT"
export GNOHOME="$GNOHOME"
export PATH="$BIN:\$PATH"
EOF
		echo "appended GNOROOT / GNOHOME / PATH block to ~/.bashrc"
	fi
fi

# ---- 5. verify --------------------------------------------------------------
say "step 5: verify the toolchain"
export GNOROOT="$SRC_ROOT"
gno version
# gnokey --help prints the full usage but exits non-zero by design;
# tolerate that exit code so set -e does not stop here.
if ! gnokey --help; then
	echo "(note: gnokey --help exits non-zero by design; the usage above is complete)"
fi

PROJ_ROOT=$(cd "$(dirname "$0")/.." && pwd)
say "step 6: gno test ./... on $PROJ_ROOT"
cd "$PROJ_ROOT"
exec gno test ./...
