package baskets

import (
	"chain"
	"strconv"
	"strings"
	"testing"

	"gno.land/p/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/basketmath"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/mxstocks"
	"gno.land/r/nt/grc20reg/v0"
)

// Every test creates its own basket (unique symbol) and uses its own
// users, so tests are independent of each other and of execution order.
// Cross-test global state (basket ids, share token ids, the mxstocks
// faucet cooldown) is only ever asserted relatively.

func vaultAddr() address {
	return chain.PackageAddress(mxstocks.BasketsPath)
}

// claim mints `amount` of `symbol` for `user` (via the mxstocks faucet)
// and approves the vault to pull exactly that much.
func claim(cur realm, t *testing.T, user address, symbol string, amount int64) {
	t.Helper()
	testing.SetOriginCaller(user)
	mxstocks.Faucet(cross(cur), symbol)
	mxstocks.Approve(cross(cur), symbol, vaultAddr(), amount)
}

func assertInt64s(t *testing.T, name string, expected, actual []int64) {
	t.Helper()
	if len(expected) != len(actual) {
		t.Errorf("%s: want len %d got %d", name, len(expected), len(actual))
		return
	}
	for i := range expected {
		if expected[i] != actual[i] {
			t.Errorf("%s[%d]: want %d got %d", name, i, expected[i], actual[i])
		}
	}
}

func assertStrings(t *testing.T, name string, expected, actual []string) {
	t.Helper()
	if len(expected) != len(actual) {
		t.Errorf("%s: want len %d got %d", name, len(expected), len(actual))
		return
	}
	for i := range expected {
		if expected[i] != actual[i] {
			t.Errorf("%s[%d]: want %q got %q", name, i, expected[i], actual[i])
		}
	}
}

// mix7 is the standard seven-stock mix: one whole token per whole share.
func mix7() []string {
	mix := make([]string, 0, 7)
	for _, sym := range mxstocks.Symbols() {
		mix = append(mix, mxstocks.TokenKey(sym)+":1000000")
	}
	return mix
}

func TestCreateBasket(cur realm, t *testing.T) {
	// A user with no balances and no allowances can create a basket.
	creator := testutils.TestAddress("m7creator")
	testing.SetOriginCaller(creator)
	id := CreateBasket(cross(cur), "Magnificent Seven", "M7", mix7()...)
	uassert.True(t, id >= 1, "id must be positive")

	uassert.Equal(t, "Magnificent Seven", BasketName(id))
	uassert.Equal(t, "M7", BasketSymbol(id))

	shareKey := BasketShareKey(id)
	uassert.Equal(t, "gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets.M7", shareKey)
	share := grc20reg.Get(shareKey)
	uassert.True(t, share != nil, "share token should be registered")
	uassert.Equal(t, "Magnificent Seven", share.GetName())
	uassert.Equal(t, "M7", share.GetSymbol())
	uassert.Equal(t, 6, share.GetDecimals())

	assertStrings(t, "constituent keys", mix7Keys(), BasketConstituentKeys(id))
	units := make([]int64, 7)
	for i := range units {
		units[i] = 1_000_000
	}
	assertInt64s(t, "units", units, BasketUnits(id))

	uassert.True(t, BasketHoldings(id) == nil, "holdings nil before first deposit")
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.Equal(t, int64(0), ShareBalanceOf(id, creator))
	uassert.True(t, NumBaskets() >= 1)

	found := false
	for _, bid := range BasketIDs() {
		if bid == id {
			found = true
		}
	}
	uassert.True(t, found, "BasketIDs should contain the new id")
}

func mix7Keys() []string {
	keys := make([]string, 0, 7)
	for _, sym := range mxstocks.Symbols() {
		keys = append(keys, mxstocks.TokenKey(sym))
	}
	return keys
}

func TestCreateBasketIDIncrements(cur realm, t *testing.T) {
	user := testutils.TestAddress("sequser")
	testing.SetOriginCaller(user)
	mix := []string{mxstocks.TokenKey("mAAPL") + ":1000000"}
	id1 := CreateBasket(cross(cur), "First", "SEQA", mix...)
	id2 := CreateBasket(cross(cur), "Second", "SEQB", mix...)
	uassert.True(t, id2 > id1, "ids must increase")
}

func TestCreateBasketEmptyConstituents(cur realm, t *testing.T) {
	user := testutils.TestAddress("emptyuser")
	testing.SetOriginCaller(user)
	uassert.AbortsContains(t, cur, "no constituents", func() {
		CreateBasket(cross(cur), "Empty", "EMPT")
	})
}

func TestCreateBasketBadConstituentFormat(cur realm, t *testing.T) {
	user := testutils.TestAddress("fmtuser")
	testing.SetOriginCaller(user)
	key := mxstocks.TokenKey("mAAPL")

	uassert.AbortsContains(t, cur, "invalid constituent", func() {
		CreateBasket(cross(cur), "Bad", "BADF", key) // no units part
	})
	uassert.AbortsContains(t, cur, "invalid constituent", func() {
		CreateBasket(cross(cur), "Bad", "BADG", key+":")
	})
	uassert.AbortsContains(t, cur, "invalid constituent units", func() {
		CreateBasket(cross(cur), "Bad", "BADH", key+":abc")
	})
	uassert.AbortsContains(t, cur, "units", func() {
		CreateBasket(cross(cur), "Bad", "BADI", key+":0")
	})
}

func TestCreateBasketUnknownTokenKey(cur realm, t *testing.T) {
	user := testutils.TestAddress("unknownuser")
	testing.SetOriginCaller(user)
	uassert.AbortsContains(t, cur, "unknown token", func() {
		CreateBasket(cross(cur), "Bad", "UNKN", "gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/mxstocks.mNOPE:1000000")
	})
}

func TestCreateBasketDuplicateConstituent(cur realm, t *testing.T) {
	user := testutils.TestAddress("dupuser")
	testing.SetOriginCaller(user)
	key := mxstocks.TokenKey("mAAPL") + ":1000000"
	uassert.AbortsContains(t, cur, "duplicate token", func() {
		CreateBasket(cross(cur), "Dup", "DUPC", key, key)
	})
}

func TestCreateBasketDuplicateSymbol(cur realm, t *testing.T) {
	user := testutils.TestAddress("dupsym")
	testing.SetOriginCaller(user)
	mix := []string{mxstocks.TokenKey("mAAPL") + ":1000000"}
	CreateBasket(cross(cur), "Once", "DUP", mix...)
	uassert.AbortsContains(t, cur, "symbol already used", func() {
		CreateBasket(cross(cur), "Twice", "DUP", mix...)
	})
}

func TestDepositFirstShares(cur realm, t *testing.T) {
	alice := testutils.TestAddress("m7alice")
	testing.SetOriginCaller(alice)
	id := CreateBasket(cross(cur), "First Deposit", "FST", mix7()...)

	// Exact approvals for a 5-share deposit.
	for _, sym := range mxstocks.Symbols() {
		claim(cur, t, alice, sym, 5_000_000)
	}
	Deposit(cross(cur), id, 5_000_000, 0)

	uassert.Equal(t, int64(5_000_000), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(5_000_000), BasketSupply(id))
	holdings := make([]int64, 7)
	for i := range holdings {
		holdings[i] = 5_000_000
	}
	assertInt64s(t, "holdings", holdings, BasketHoldings(id))
	// 1000 whole tokens claimed per symbol, 5 pulled.
	uassert.Equal(t, int64(1_000_000_000-5_000_000), mxstocks.BalanceOf("mAAPL", alice))
}

func TestDepositLaterProRata(cur realm, t *testing.T) {
	// Units are 1 whole token per whole share, so after a first deposit
	// the live mix H/S stays 1:1 and a second deposit pulls the same
	// per share — this time priced by the holdings, not the table.
	bob := testutils.TestAddress("m7bob")
	testing.SetOriginCaller(bob)
	id := CreateBasket(cross(cur), "Later Pro Rata", "PRO", mix7()...)

	for _, sym := range mxstocks.Symbols() {
		claim(cur, t, bob, sym, 4_000_000)
	}
	Deposit(cross(cur), id, 2_000_000, 0)
	assertInt64s(t, "holdings after first", repeatInt64(2_000_000, 7), BasketHoldings(id))

	Deposit(cross(cur), id, 2_000_000, 0)
	// ceil(2000000 * 2000000 / 2000000) = 2000000 per constituent.
	assertInt64s(t, "holdings after second", repeatInt64(4_000_000, 7), BasketHoldings(id))
	uassert.Equal(t, int64(4_000_000), BasketSupply(id))
	uassert.Equal(t, int64(4_000_000), ShareBalanceOf(id, bob))
	uassert.Equal(t, int64(1_000_000_000-4_000_000), mxstocks.BalanceOf("mAAPL", bob))
}

func TestDepositRoundsUpFirst(cur realm, t *testing.T) {
	// Units 1.5 mAAPL and 0.7 mMSFT per whole share; depositing
	// 1.000001 shares must pull ceil of both products.
	user := testutils.TestAddress("roundup")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Rounding", "RNDU",
		mxstocks.TokenKey("mAAPL")+":1500000",
		mxstocks.TokenKey("mMSFT")+":700000",
	)

	claim(cur, t, user, "mAAPL", 2_000_000)
	claim(cur, t, user, "mMSFT", 1_000_000)
	Deposit(cross(cur), id, 1_000_001, 0)

	uassert.Equal(t, int64(1_000_001), ShareBalanceOf(id, user))
	expected := []int64{1_500_002, 700_001}
	assertInt64s(t, "holdings", expected, BasketHoldings(id))
}

func TestDepositRoundsUpSecond(cur realm, t *testing.T) {
	// A second deposit is priced by the live mix, also rounding up.
	user := testutils.TestAddress("roundup2")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Rounding Two", "RNDV",
		mxstocks.TokenKey("mAAPL")+":1500000",
		mxstocks.TokenKey("mMSFT")+":700000",
	)

	// One claim with an allowance that covers both deposits (the faucet
	// has a per-(caller, symbol) cooldown; approvals do not).
	claim(cur, t, user, "mAAPL", 10_000_000)
	claim(cur, t, user, "mMSFT", 10_000_000)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [3000000, 1400000]

	supplyBefore := BasketSupply(id)
	holdingsBefore := BasketHoldings(id)
	balBefore := mxstocks.BalanceOf("mAAPL", user)

	Deposit(cross(cur), id, 999_999, 0)

	// Expected pulls are ceil(999999*h/supply) — computed by the
	// independently tested pure package, not by re-reading vault state.
	expected, err := basketmath.DepositAmounts(999_999, supplyBefore, holdingsBefore)
	if err != nil {
		t.Fatalf("basketmath: %s", err.Error())
	}
	assertInt64s(t, "holdings after", addSlices(holdingsBefore, expected), BasketHoldings(id))
	uassert.Equal(t, balBefore-expected[0], mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, supplyBefore+999_999, BasketSupply(id))
}

func TestDepositAllOrNothing(cur realm, t *testing.T) {
	// One short allowance aborts the whole deposit: the vault keeps
	// nothing from the constituents that would have gone through.
	user := testutils.TestAddress("allornothing")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "All Or Nothing", "DUST",
		mxstocks.TokenKey("mAAPL")+":1000000",
		mxstocks.TokenKey("mMSFT")+":3",
	)

	claim(cur, t, user, "mAAPL", 2_000_000)
	testing.SetOriginCaller(user)
	mxstocks.Faucet(cross(cur), "mMSFT")
	mxstocks.Approve(cross(cur), "mMSFT", vaultAddr(), 5) // one short of 6

	supplyBefore := BasketSupply(id)
	holdingsBefore := BasketHoldings(id)

	uassert.AbortsContains(t, cur, "insufficient allowance", func() {
		Deposit(cross(cur), id, 2_000_000, 0)
	})

	// All-or-nothing: the vault keeps no shares and no tracked state.
	// (On-chain the whole message is cache-wrapped and reverted on the
	// abort — tm2 baseapp — so balances revert too; the unit-test
	// harness catches the panic without a rollback, so intermediate
	// token movements of the aborted call are not asserted here.)
	uassert.Equal(t, int64(0), ShareBalanceOf(id, user))
	uassert.Equal(t, supplyBefore, BasketSupply(id))
	if holdingsBefore == nil {
		uassert.True(t, BasketHoldings(id) == nil, "holdings still nil")
	} else {
		assertInt64s(t, "holdings", holdingsBefore, BasketHoldings(id))
	}
}

func TestDepositMissingAllowance(cur realm, t *testing.T) {
	user := testutils.TestAddress("noallowance")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "No Allowance", "NOAP",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	testing.SetOriginCaller(user)
	mxstocks.Faucet(cross(cur), "mAAPL") // balance but no approval

	uassert.AbortsContains(t, cur, "insufficient allowance", func() {
		Deposit(cross(cur), id, 1_000_000, 0)
	})
	uassert.Equal(t, int64(1_000_000_000), mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, int64(0), BasketSupply(id))
}

func TestDepositZeroAmount(cur realm, t *testing.T) {
	user := testutils.TestAddress("zeroamount")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Zero Amount", "ZERO",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	uassert.AbortsContains(t, cur, "shares must be positive", func() {
		Deposit(cross(cur), id, 0, 0)
	})
	uassert.AbortsContains(t, cur, "shares must be positive", func() {
		Deposit(cross(cur), id, -1, 0)
	})
}

func TestDepositUnknownBasket(cur realm, t *testing.T) {
	user := testutils.TestAddress("unknownbasket")
	testing.SetOriginCaller(user)
	uassert.AbortsContains(t, cur, "unknown basket", func() {
		Deposit(cross(cur), 999_999, 1, 0)
	})
}

func TestRedeemProRata(cur realm, t *testing.T) {
	user := testutils.TestAddress("redeempro")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Redeem Pro Rata", "REDM",
		mxstocks.TokenKey("mAAPL")+":1000000",
		mxstocks.TokenKey("mMSFT")+":3",
	)

	claim(cur, t, user, "mAAPL", 2_000_000)
	claim(cur, t, user, "mMSFT", 6)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [2000000, 6]

	balAAPL := mxstocks.BalanceOf("mAAPL", user)
	balMSFT := mxstocks.BalanceOf("mMSFT", user)

	Redeem(cross(cur), id, 400_000)
	// floor(400000*2000000/2000000) = 400000, floor(400000*6/2000000) = 1.
	uassert.Equal(t, int64(1_600_000), ShareBalanceOf(id, user))
	uassert.Equal(t, int64(1_600_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{1_600_000, 5}, BasketHoldings(id))
	uassert.Equal(t, balAAPL+400_000, mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, balMSFT+1, mxstocks.BalanceOf("mMSFT", user))
}

func TestRedeemRoundsDown(cur realm, t *testing.T) {
	user := testutils.TestAddress("roundedown")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Rounds Down", "RNDD",
		mxstocks.TokenKey("mAAPL")+":1500000",
		mxstocks.TokenKey("mMSFT")+":700000",
	)

	claim(cur, t, user, "mAAPL", 4_000_000)
	claim(cur, t, user, "mMSFT", 2_000_000)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [3000000, 1400000]

	balAAPL := mxstocks.BalanceOf("mAAPL", user)
	balMSFT := mxstocks.BalanceOf("mMSFT", user)

	Redeem(cross(cur), id, 999_999)
	// floor(999999*3000000/2000000) = 1499998,
	// floor(999999*1400000/2000000) = 699999.
	uassert.Equal(t, int64(1_000_001), ShareBalanceOf(id, user))
	assertInt64s(t, "holdings", []int64{3_000_000 - 1_499_998, 1_400_000 - 699_999}, BasketHoldings(id))
	uassert.Equal(t, balAAPL+1_499_998, mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, balMSFT+699_999, mxstocks.BalanceOf("mMSFT", user))
}

func TestRedeemMinSupply(cur realm, t *testing.T) {
	user := testutils.TestAddress("minsupply")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Min Supply", "MINS",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	claim(cur, t, user, "mAAPL", 2_000_000)
	Deposit(cross(cur), id, 2_000_000, 0)

	// Leaving 0.5 shares standing: rejected.
	uassert.AbortsContains(t, cur, "below minimum", func() {
		Redeem(cross(cur), id, 1_500_000)
	})
	uassert.Equal(t, int64(2_000_000), BasketSupply(id))

	// Leaving exactly one whole share: allowed.
	Redeem(cross(cur), id, 1_000_000)
	uassert.Equal(t, MinBasketSupply, BasketSupply(id))

	// Leaving exactly zero: allowed, holdings reset.
	Redeem(cross(cur), id, 1_000_000)
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.True(t, BasketHoldings(id) == nil, "holdings reset to nil")
}

func TestRedeemZeroAndExcess(cur realm, t *testing.T) {
	alice := testutils.TestAddress("zeroexcess")
	bob := testutils.TestAddress("zeroexcess2")
	testing.SetOriginCaller(alice)
	id := CreateBasket(cross(cur), "Zero Excess", "ZRX",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	// Alice holds 1M shares, bob 2M: supply 3M.
	claim(cur, t, alice, "mAAPL", 1_000_000)
	Deposit(cross(cur), id, 1_000_000, 0)
	claim(cur, t, bob, "mAAPL", 2_000_000)
	Deposit(cross(cur), id, 2_000_000, 0)

	uassert.AbortsContains(t, cur, "shares must be positive", func() {
		Redeem(cross(cur), id, 0)
	})
	// More shares than alice's balance (but within the supply): the
	// burn refuses before anything is paid out.
	testing.SetOriginCaller(alice)
	uassert.AbortsContains(t, cur, "insufficient balance", func() {
		Redeem(cross(cur), id, 1_500_000)
	})
	// More shares than the whole supply.
	uassert.AbortsContains(t, cur, "shares exceed total supply", func() {
		Redeem(cross(cur), id, 4_000_000)
	})
	uassert.Equal(t, int64(3_000_000), BasketSupply(id))
	uassert.Equal(t, int64(1_000_000), ShareBalanceOf(id, alice))
}

func TestRedeemZeroTokenAmount(cur realm, t *testing.T) {
	// A redemption that would move only some constituents is rejected:
	// dust must not strand a token inside a basket.
	user := testutils.TestAddress("zerotoken")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Zero Token", "ZTKN",
		mxstocks.TokenKey("mAAPL")+":1000000",
		mxstocks.TokenKey("mMSFT")+":3",
	)

	claim(cur, t, user, "mAAPL", 2_000_000)
	claim(cur, t, user, "mMSFT", 6)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [2000000, 6]

	balAAPL := mxstocks.BalanceOf("mAAPL", user)

	// floor(300000*6/2000000) = 0: the mMSFT leg rounds to nothing.
	uassert.AbortsContains(t, cur, "zero token amount", func() {
		Redeem(cross(cur), id, 300_000)
	})
	uassert.Equal(t, int64(2_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{2_000_000, 6}, BasketHoldings(id))
	uassert.Equal(t, balAAPL, mxstocks.BalanceOf("mAAPL", user))
}

func TestRedeemUnknownBasket(cur realm, t *testing.T) {
	user := testutils.TestAddress("unknownredeem")
	testing.SetOriginCaller(user)
	uassert.AbortsContains(t, cur, "unknown basket", func() {
		Redeem(cross(cur), 999_999, 1)
	})
}

func TestLifecycleFullRound(cur realm, t *testing.T) {
	user := testutils.TestAddress("lifecycle")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Lifecycle", "LIFE",
		mxstocks.TokenKey("mAAPL")+":1000000",
		mxstocks.TokenKey("mMSFT")+":1000000",
	)

	// One claim per symbol with an allowance covering both rounds.
	claim(cur, t, user, "mAAPL", 2_500_000)
	claim(cur, t, user, "mMSFT", 2_500_000)

	// Round one: deposit, redeem all.
	Deposit(cross(cur), id, 1_500_000, 0)
	uassert.Equal(t, int64(1_500_000), BasketSupply(id))

	Redeem(cross(cur), id, 1_500_000)
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.True(t, BasketHoldings(id) == nil, "holdings reset")
	// Balances are back to the faucet amount: the full redemption paid
	// exactly the deposited mix back.
	uassert.Equal(t, int64(1_000_000_000), mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, int64(1_000_000_000), mxstocks.BalanceOf("mMSFT", user))

	// Round two: the vault prices by the units table again.
	Deposit(cross(cur), id, 1_000_000, 0)
	uassert.Equal(t, int64(1_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{1_000_000, 1_000_000}, BasketHoldings(id))
}

func TestShareTransferApprove(cur realm, t *testing.T) {
	alice := testutils.TestAddress("sharealice")
	bob := testutils.TestAddress("sharebob")
	carol := testutils.TestAddress("sharecarol")
	dave := testutils.TestAddress("sharedave")

	testing.SetOriginCaller(alice)
	id := CreateBasket(cross(cur), "Share Moves", "SHR",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)
	claim(cur, t, alice, "mAAPL", 2_000_000)
	Deposit(cross(cur), id, 2_000_000, 0)

	// Plain share transfer.
	testing.SetOriginCaller(alice)
	TransferShares(cross(cur), id, bob, 500_000)
	uassert.Equal(t, int64(1_500_000), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(500_000), ShareBalanceOf(id, bob))
	uassert.Equal(t, int64(2_000_000), BasketSupply(id))

	// Allowance-based share transfer.
	ApproveShares(cross(cur), id, carol, 300_000)
	uassert.Equal(t, int64(300_000), ShareAllowance(id, alice, carol))

	testing.SetOriginCaller(carol)
	TransferFromShares(cross(cur), id, alice, dave, 200_000)
	uassert.Equal(t, int64(100_000), ShareAllowance(id, alice, carol))
	uassert.Equal(t, int64(1_300_000), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(200_000), ShareBalanceOf(id, dave))
}

func TestViewsRejectUnknownBasket(cur realm, t *testing.T) {
	user := testutils.TestAddress("viewuser")
	// Views are plain (non-crossing) functions: a bad id is a panic.
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketName(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketSymbol(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketShareKey(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketConstituentKeys(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketUnits(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketHoldings(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketSupply(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { ShareBalanceOf(999_999, user) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketCreator(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketDepositFeeBps(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketDepositCount(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { BasketSupplyHistory(999_999) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { QuoteDeposit(999_999, 1) })
	uassert.PanicsContains(t, cur, "unknown basket", func() { QuoteRedeem(999_999, 1) })
}

func TestRenderHome(cur realm, t *testing.T) {
	testing.SetOriginCaller(testutils.TestAddress("pagemaker"))
	CreateBasket(cross(cur), "Page Basket", "PAGE",
		mxstocks.TokenKey("mAAPL")+":1234567",
	)

	page := Render("")
	for _, want := range []string{
		"Id", "Name", "Symbol", "Constituents", "Total shares",
		"Page Basket", "PAGE",
		"mAAPL:1.234567",
		"0.000000",
		"CreateBasket", "Deposit", "Redeem",
		"gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets",
	} {
		uassert.True(t, strings.Contains(page, want), "page should contain "+want)
	}
}

func TestRenderNotFound(cur realm, t *testing.T) {
	page := Render("anything/else")
	uassert.True(t, strings.Contains(page, "not found"))
	uassert.False(t, strings.Contains(page, "CreateBasket"))
}

func TestRenderBasketPage(cur realm, t *testing.T) {
	user := testutils.TestAddress("pagedetail")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Page Detail", "PGB",
		mxstocks.TokenKey("mAAPL")+":1000000",
		mxstocks.TokenKey("mMSFT")+":700000",
	)
	claim(cur, t, user, "mAAPL", 2_000_000)
	claim(cur, t, user, "mMSFT", 2_000_000)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [2000000, 1400000]

	page := Render(strconv.FormatUint(id, 10))
	vault := chain.PackageAddress(mxstocks.BasketsPath).String()
	idStr := strconv.FormatUint(id, 10)

	for _, want := range []string{
		"Page Detail", "PGB",
		"gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets.PGB", // the share token key
		"2.000000",                        // total shares
		"1.400000",                        // mMSFT tracked holdings
		"$help&func=Faucet", "symbol=mAAPL", "symbol=mMSFT",
		"$help&func=Approve", "spender=" + vault,
		"amount=1000000", // mAAPL one-share cost, live
		"amount=700000",  // mMSFT one-share cost, live
		"$help&func=Deposit", "basketID=" + idStr, "maxFeeBps=0",
		"$help&func=DepositBest", "maxFeeBps=0",
		"$help&func=Redeem", "shares=1000000",
		"$help&func=TransferShares",
		"$help&func=ApproveShares",
		"$help&func=SetDepositFee",
		"Events", "Activity",
		"## Trend",
		"0.000000 → 2.000000",
	} {
		uassert.True(t, strings.Contains(page, want), "page should contain "+want)
	}
}

func TestRenderBasketPageUnknownID(cur realm, t *testing.T) {
	page := Render("999999")
	uassert.True(t, strings.Contains(page, "not found"))
	uassert.False(t, strings.Contains(page, "func=Deposit"))
}

func TestRenderSanitizesName(cur realm, t *testing.T) {
	user := testutils.TestAddress("evilname")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Evil | [click](https://evil.example) Name", "EVIL",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	for name, page := range map[string]string{
		"home":   Render(""),
		"detail": Render(strconv.FormatUint(id, 10)),
	} {
		uassert.True(t, strings.Contains(page, "Evil"), name+" page should show the name")
		// The markdown link and pipe must not survive into the page.
		uassert.False(t, strings.Contains(page, "[click](https://evil.example"),
			name+" page must sanitize the name")
	}
}

func TestRenderActivityFeedAndBound(cur realm, t *testing.T) {
	user := testutils.TestAddress("feeduser")
	for i := 0; i < 60; i++ {
		recordActivity("Deposit", 1, user, int64(i))
	}
	// The feed is capped at maxActivity, keeping the newest entries.
	uassert.Equal(t, maxActivity, len(activity))
	uassert.Equal(t, int64(59), activity[len(activity)-1].Shares)

	home := Render("")
	uassert.True(t, strings.Contains(home, "Recent activity"))
	uassert.True(t, strings.Contains(home, "(/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets:1)"))
	uassert.True(t, strings.Contains(home, user.String()))
}

// addSlices sums two parallel amount slices for expected-state checks.
func addSlices(a, b []int64) []int64 {
	out := make([]int64, len(a))
	for i := range a {
		out[i] = a[i] + b[i]
	}
	return out
}

// repeatInt64 makes a same-value slice for expected-state checks.
func repeatInt64(v int64, n int) []int64 {
	out := make([]int64, n)
	for i := range out {
		out[i] = v
	}
	return out
}

func TestSetDepositFeePolicy(cur realm, t *testing.T) {
	creator := testutils.TestAddress("feeowner")
	other := testutils.TestAddress("feeother")
	testing.SetOriginCaller(creator)
	id := CreateBasket(cross(cur), "Fee Policy", "FEEP",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	uassert.Equal(t, int64(0), BasketDepositFeeBps(id), "no fee by default")
	uassert.Equal(t, creator.String(), BasketCreator(id).String())

	// Bounds: negative and above the cap are refused, state unchanged.
	uassert.AbortsContains(t, cur, "within 0..1000 bps", func() {
		SetDepositFee(cross(cur), id, -1)
	})
	uassert.AbortsContains(t, cur, "within 0..1000 bps", func() {
		SetDepositFee(cross(cur), id, 1001)
	})
	uassert.Equal(t, int64(0), BasketDepositFeeBps(id))

	// Exactly the cap is accepted.
	SetDepositFee(cross(cur), id, MaxDepositFeeBps)
	uassert.Equal(t, int64(1000), BasketDepositFeeBps(id))
	SetDepositFee(cross(cur), id, 0)
	uassert.Equal(t, int64(0), BasketDepositFeeBps(id))

	// Only the creator may set it.
	testing.SetOriginCaller(other)
	uassert.AbortsContains(t, cur, "only the creator", func() {
		SetDepositFee(cross(cur), id, 100)
	})

	testing.SetOriginCaller(creator)
	SetDepositFee(cross(cur), id, 100)
	uassert.Equal(t, int64(100), BasketDepositFeeBps(id))
	SetDepositFee(cross(cur), id, 0) // and back to no fee
	uassert.Equal(t, int64(0), BasketDepositFeeBps(id))
}

func TestDepositFeeShares(cur realm, t *testing.T) {
	creator := testutils.TestAddress("feecreator")
	alice := testutils.TestAddress("feealice")
	bob := testutils.TestAddress("feebob")

	testing.SetOriginCaller(creator)
	id := CreateBasket(cross(cur), "Fee Fund", "FEES",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)
	SetDepositFee(cross(cur), id, 100) // 1%

	// Alice deposits 5 shares: the fee is floor(5M*100/10000) = 50000
	// raw shares (0.050000); the depositor keeps the rest and the mix
	// still backs every minted share exactly.
	claim(cur, t, alice, "mAAPL", 5_000_000)
	Deposit(cross(cur), id, 5_000_000, 100) // accepts the quoted 1% fee
	uassert.Equal(t, int64(4_950_000), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(50_000), ShareBalanceOf(id, creator))
	uassert.Equal(t, int64(5_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{5_000_000}, BasketHoldings(id))
	// The fee never touches the tracked mix: the live one-share cost
	// is still the units-table price.
	uassert.Equal(t, int64(1_000_000), oneShareCost(mustGetBasket(id), 0))

	// The fee shares are ordinary shares: the creator can redeem them.
	testing.SetOriginCaller(creator)
	Redeem(cross(cur), id, 50_000)
	uassert.Equal(t, int64(0), ShareBalanceOf(id, creator))
	uassert.Equal(t, int64(4_950_000), BasketSupply(id))
	uassert.Equal(t, int64(50_000), mxstocks.BalanceOf("mAAPL", creator))

	// A raised fee applies to the next deposit only.
	SetDepositFee(cross(cur), id, 1000) // 10%
	claim(cur, t, bob, "mAAPL", 3_000_000)
	Deposit(cross(cur), id, 3_000_000, 1000) // accepts the raised fee
	uassert.Equal(t, int64(2_700_000), ShareBalanceOf(id, bob))
	uassert.Equal(t, int64(300_000), ShareBalanceOf(id, creator))
	uassert.Equal(t, int64(7_950_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{7_950_000}, BasketHoldings(id))

	// The fee line shows on the page, and the fee is readable as a
	// percentage.
	page := Render(strconv.FormatUint(id, 10))
	uassert.True(t, strings.Contains(page, "10.00%"), "page should show the fee")
}

func TestDepositBest(cur realm, t *testing.T) {
	creator := testutils.TestAddress("bestcreator")
	alice := testutils.TestAddress("bestalice")
	bob := testutils.TestAddress("bestbob")
	carol := testutils.TestAddress("bestcarol")

	testing.SetOriginCaller(creator)
	id := CreateBasket(cross(cur), "Best Deposit", "BEST",
		mxstocks.TokenKey("mAAPL")+":25000000", // 25 mAAPL per whole share
	)

	// Fresh basket: alice's whole faucet claim of 1000.000000 mAAPL
	// allows exactly floor(1000e6*1e6/25e6) = 40 whole shares, and the
	// deposit pulls her balance and allowance to exactly zero.
	claim(cur, t, alice, "mAAPL", 1_000_000_000)
	got := DepositBest(cross(cur), id, 0)
	uassert.Equal(t, int64(40_000_000), got)
	uassert.Equal(t, int64(40_000_000), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(40_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{1_000_000_000}, BasketHoldings(id))
	uassert.Equal(t, int64(0), mxstocks.BalanceOf("mAAPL", alice))
	uassert.Equal(t, int64(0), mxstocks.Allowance("mAAPL", alice, vaultAddr()))

	// Live price: bob's 1000.000000 against holdings 1000.000000 and a
	// supply of 40 shares also allows exactly 40 whole shares.
	claim(cur, t, bob, "mAAPL", 1_000_000_000)
	got = DepositBest(cross(cur), id, 0)
	uassert.Equal(t, int64(40_000_000), got)
	uassert.Equal(t, int64(80_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{2_000_000_000}, BasketHoldings(id))
	uassert.Equal(t, int64(0), mxstocks.BalanceOf("mAAPL", bob))

	// Nothing to deposit: carol never claimed.
	testing.SetOriginCaller(carol)
	uassert.AbortsContains(t, cur, "allow no shares", func() {
		DepositBest(cross(cur), id, 0)
	})
}

func TestDepositBestWithFee(cur realm, t *testing.T) {
	creator := testutils.TestAddress("bestfeeowner")
	dave := testutils.TestAddress("bestdave")

	testing.SetOriginCaller(creator)
	id := CreateBasket(cross(cur), "Best Fee", "BSTF",
		mxstocks.TokenKey("mAAPL")+":25000000",
	)
	SetDepositFee(cross(cur), id, 1000) // 10%

	claim(cur, t, dave, "mAAPL", 1_000_000_000)
	got := DepositBest(cross(cur), id, 1000) // accepts the 10% fee
	// 40 whole shares best; a tenth of the mint goes to the creator.
	uassert.Equal(t, int64(36_000_000), got)
	uassert.Equal(t, int64(36_000_000), ShareBalanceOf(id, dave))
	uassert.Equal(t, int64(4_000_000), ShareBalanceOf(id, creator))
	uassert.Equal(t, int64(40_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{1_000_000_000}, BasketHoldings(id))
}

func TestSparkline(t *testing.T) {
	uassert.Equal(t, "", sparkline(nil))
	uassert.Equal(t, "▅", sparkline([]int64{7}))         // single point: middle bar
	uassert.Equal(t, "▅▅▅", sparkline([]int64{4, 4, 4})) // flat: middle bars
	uassert.Equal(t, "▁▂▄▆█", sparkline([]int64{0, 1, 2, 3, 4}))
	uassert.Equal(t, "█▆▄▂▁", sparkline([]int64{4, 3, 2, 1, 0}))
}

func TestSupplyHistoryAndCap(cur realm, t *testing.T) {
	user := testutils.TestAddress("historyuser")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "History", "HIST",
		mxstocks.TokenKey("mAAPL")+":3",
	)

	// One whole share to open (the first-deposit minimum), then 20
	// tiny deposits of 334 raw shares each: each tiny deposit pulls
	// ceil(334*3/1e6) = 1 mAAPL, so the trend window fills past its
	// cap and keeps the newest points.
	claim(cur, t, user, "mAAPL", 23)
	Deposit(cross(cur), id, 1_000_000, 0)
	for i := 0; i < 20; i++ {
		Deposit(cross(cur), id, 334, 0)
	}

	h := BasketSupplyHistory(id)
	uassert.Equal(t, maxSupplyHistory, len(h))
	uassert.Equal(t, int64(1_000_000+20*334), h[len(h)-1])
	// The creation point and the first five deposits have dropped off;
	// the window starts at the sixth deposit's supply.
	uassert.Equal(t, int64(1_000_000+5*334), h[0])

	page := Render(strconv.FormatUint(id, 10))
	uassert.True(t, strings.Contains(page, "## Trend"), "page should show the trend")
	uassert.True(t, strings.Contains(page, "1.006680"), "page should show the latest supply")
}

func TestLeaderboardRender(cur realm, t *testing.T) {
	alice := testutils.TestAddress("lbalice")
	bob := testutils.TestAddress("lbbob")

	testing.SetOriginCaller(alice)
	idA := CreateBasket(cross(cur), "Leader One", "LBA",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)
	testing.SetOriginCaller(bob)
	idB := CreateBasket(cross(cur), "Leader Two", "LBB",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	// Basket A takes thirty deposits, basket B twenty. Under the
	// leaderboard's row cap both still land in the shown rows, A above
	// B — the only heavier basket in the shared realm is HIST (21
	// deposits) from an earlier test.
	claim(cur, t, alice, "mAAPL", 30_000_000)
	for i := 0; i < 30; i++ {
		Deposit(cross(cur), idA, 1_000_000, 0)
	}
	claim(cur, t, bob, "mAAPL", 20_000_000)
	for i := 0; i < 20; i++ {
		Deposit(cross(cur), idB, 1_000_000, 0)
	}

	uassert.Equal(t, int64(30), BasketDepositCount(idA))
	uassert.Equal(t, int64(20), BasketDepositCount(idB))

	home := Render("")
	uassert.True(t, strings.Contains(home, "## Leaderboard"), "home should have a leaderboard")
	lb := home[strings.Index(home, "## Leaderboard"):]
	// A (3 deposits) must be listed above B (1 deposit).
	uassert.True(t, strings.Index(lb, "LBA") < strings.Index(lb, "LBB"),
		"leaderboard must rank by deposits taken")
	// The rising basket's trend ends on the top bar.
	uassert.True(t, strings.Contains(lb, "█"), "trend bars must render")
}

func TestDepositFirstMinimum(cur realm, t *testing.T) {
	user := testutils.TestAddress("firstmin")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "First Minimum", "FMIN",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)
	claim(cur, t, user, "mAAPL", 1_000_000)

	// A basket never opens on dust: the first deposit must buy at
	// least one whole share, and nothing moves when it does not.
	for _, amount := range []int64{1, 999_999} {
		uassert.AbortsContains(t, cur, "first deposit must be at least one whole share", func() {
			Deposit(cross(cur), id, amount, 0)
		})
	}
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.Equal(t, int64(1_000_000_000), mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, int64(1_000_000), mxstocks.Allowance("mAAPL", user, vaultAddr()))

	Deposit(cross(cur), id, 1_000_000, 0) // exactly one whole share: allowed
	uassert.Equal(t, int64(1_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{1_000_000}, BasketHoldings(id))
}

func TestCreateBasketMaxConstituents(cur realm, t *testing.T) {
	user := testutils.TestAddress("maxconst")
	testing.SetOriginCaller(user)
	id1 := CreateBasket(cross(cur), "Helper One", "MXC1",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)
	id2 := CreateBasket(cross(cur), "Helper Two", "MXC2",
		mxstocks.TokenKey("mMSFT")+":1000000",
	)

	// The seven stock tokens plus one share token: eight is fine.
	mix := make([]string, 0, 9)
	for _, sym := range mxstocks.Symbols() {
		mix = append(mix, mxstocks.TokenKey(sym)+":1000000")
	}
	mix = append(mix, BasketShareKey(id1)+":1000000")
	id := CreateBasket(cross(cur), "Eight Is Fine", "MXC8", mix...)
	uassert.Equal(t, 8, len(BasketConstituentKeys(id)))

	// Nine — one more share token — is refused.
	mix = append(mix, BasketShareKey(id2)+":1000000")
	uassert.AbortsContains(t, cur, "at most 8 constituents", func() {
		CreateBasket(cross(cur), "Nine Is Not", "MXC9", mix...)
	})
}

func TestQuoteDepositRedeem(cur realm, t *testing.T) {
	user := testutils.TestAddress("quoteuser")
	testing.SetOriginCaller(user)
	id := CreateBasket(cross(cur), "Quote", "QUOT",
		mxstocks.TokenKey("mAAPL")+":1500000",
		mxstocks.TokenKey("mMSFT")+":700000",
	)

	// Fresh basket: the quote is the units-table price of the deposit.
	assertInt64s(t, "fresh quote", []int64{3_000_000, 1_400_000}, QuoteDeposit(id, 2_000_000))

	claim(cur, t, user, "mAAPL", 5_000_000)
	claim(cur, t, user, "mMSFT", 3_000_000)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [3000000, 1400000], supply 2000000

	// Live quote — and the quote is exactly what a real deposit pulls.
	quote := QuoteDeposit(id, 1_000_000)
	assertInt64s(t, "live quote", []int64{1_500_000, 700_000}, quote)
	Deposit(cross(cur), id, 1_000_000, 0)
	assertInt64s(t, "holdings grow by the quote",
		addSlices([]int64{3_000_000, 1_400_000}, quote), BasketHoldings(id))

	// And the redeem quote is exactly what a real redemption pays.
	rquote := QuoteRedeem(id, 999_999)
	assertInt64s(t, "redeem quote", []int64{1_499_998, 699_999}, rquote)
	balAAPL := mxstocks.BalanceOf("mAAPL", user)
	balMSFT := mxstocks.BalanceOf("mMSFT", user)
	Redeem(cross(cur), id, 999_999)
	uassert.Equal(t, balAAPL+rquote[0], mxstocks.BalanceOf("mAAPL", user))
	uassert.Equal(t, balMSFT+rquote[1], mxstocks.BalanceOf("mMSFT", user))

	// The quotes reject what the actions reject. QuoteDeposit and
	// QuoteRedeem are plain (non-crossing) views, so their panics are
	// asserted with PanicsContains, like the other views.
	uassert.PanicsContains(t, cur, "shares must be positive", func() {
		QuoteDeposit(id, 0)
	})
	uassert.PanicsContains(t, cur, "shares must be positive", func() {
		QuoteRedeem(id, 0)
	})
	uassert.PanicsContains(t, cur, "shares exceed total supply", func() {
		QuoteRedeem(id, 4_000_000)
	})
	uassert.PanicsContains(t, cur, "below minimum", func() {
		QuoteRedeem(id, 1_500_001) // would leave 0.500000 shares standing
	})
}

func TestRenderHomeCapsBaskets(cur realm, t *testing.T) {
	user := testutils.TestAddress("homecap")
	testing.SetOriginCaller(user)
	before := len(BasketIDs())
	for i := 0; i < 25; i++ {
		letter := string(rune('A' + i))
		CreateBasket(cross(cur), "Home Cap "+letter, "HQ"+letter,
			mxstocks.TokenKey("mAAPL")+":1000000",
		)
	}

	home := Render("")
	want := "Showing the newest 20 of " + strconv.Itoa(before+25) + " baskets."
	uassert.True(t, strings.Contains(home, want), "page should say: "+want)

	// The list table (everything before the leaderboard) shows the
	// newest 20 of this run and drops its oldest five.
	list := home[:strings.Index(home, "## Leaderboard")]
	uassert.True(t, strings.Contains(list, "HQY"), "newest basket must be listed")
	uassert.False(t, strings.Contains(list, "HQA"), "oldest five of this run must be off the list")
}

func TestDirectTransferNotTracked(cur realm, t *testing.T) {
	alice := testutils.TestAddress("giftalice")
	bob := testutils.TestAddress("giftbob")
	testing.SetOriginCaller(alice)
	id := CreateBasket(cross(cur), "Direct Gift", "GIFT",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)
	claim(cur, t, alice, "mAAPL", 2_000_000)
	Deposit(cross(cur), id, 2_000_000, 0) // holdings [2000000], 1:1 mix

	// Bob sends mAAPL straight to the vault realm, not through Deposit.
	// The vault address is shared across tests, so its balance is only
	// ever asserted relatively (delta-wise).
	testing.SetOriginCaller(bob)
	mxstocks.Faucet(cross(cur), "mAAPL")
	vaultBefore := mxstocks.BalanceOf("mAAPL", vaultAddr())
	mxstocks.Transfer(cross(cur), "mAAPL", vaultAddr(), 500_000)

	// The realm holds the tokens, but nothing tracked changes: no
	// holdings, no price, no quote, no supply.
	uassert.Equal(t, vaultBefore+500_000, mxstocks.BalanceOf("mAAPL", vaultAddr()))
	assertInt64s(t, "holdings", []int64{2_000_000}, BasketHoldings(id))
	uassert.Equal(t, int64(2_000_000), BasketSupply(id))
	uassert.Equal(t, int64(1_000_000), oneShareCost(mustGetBasket(id), 0))
	assertInt64s(t, "quote", []int64{1_000_000}, QuoteDeposit(id, 1_000_000))

	// And a redemption pays only the tracked mix — the gift stays idle
	// in the vault, it never leaks into payouts.
	testing.SetOriginCaller(alice)
	Redeem(cross(cur), id, 1_000_000)
	uassert.Equal(t, int64(999_000_000), mxstocks.BalanceOf("mAAPL", alice))
	uassert.Equal(t, vaultBefore+500_000-1_000_000, mxstocks.BalanceOf("mAAPL", vaultAddr()))
	assertInt64s(t, "holdings", []int64{1_000_000}, BasketHoldings(id))
}

func TestDepositFeeSlippageGuard(cur realm, t *testing.T) {
	creator := testutils.TestAddress("slipcreator")
	depositor := testutils.TestAddress("slipdepositor")

	testing.SetOriginCaller(creator)
	id := CreateBasket(cross(cur), "Fee Slippage", "SLIP",
		mxstocks.TokenKey("mAAPL")+":1000000",
	)

	// The depositor quotes against a zero fee; the creator raises one
	// before the deposit lands. A maxFeeBps pinned to the stale quote
	// must revert the whole deposit.
	claim(cur, t, depositor, "mAAPL", 5_000_000)
	uassert.Equal(t, int64(0), BasketDepositFeeBps(id), "the quote saw no fee")
	testing.SetOriginCaller(creator)
	SetDepositFee(cross(cur), id, 500) // raised after the quote
	testing.SetOriginCaller(depositor)
	uassert.AbortsContains(t, cur, "exceeds maxFeeBps", func() {
		Deposit(cross(cur), id, 5_000_000, 0)
	})
	// The guard fires before anything moves: no shares, no supply, no
	// tokens pulled, allowance untouched.
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.Equal(t, int64(0), ShareBalanceOf(id, depositor))
	uassert.Equal(t, int64(1_000_000_000), mxstocks.BalanceOf("mAAPL", depositor))
	uassert.Equal(t, int64(5_000_000), mxstocks.Allowance("mAAPL", depositor, vaultAddr()))

	// maxFeeBps exactly at the current fee covers it.
	Deposit(cross(cur), id, 5_000_000, 500)
	uassert.Equal(t, int64(4_750_000), ShareBalanceOf(id, depositor))
	uassert.Equal(t, int64(250_000), ShareBalanceOf(id, creator))
	uassert.Equal(t, int64(5_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{5_000_000}, BasketHoldings(id))

	// A ceiling above the quote-time fee still covers a later raise
	// within it: quoted at 500, accepting up to 700, fee raised to 700.
	testing.SetOriginCaller(creator)
	SetDepositFee(cross(cur), id, 700)
	testing.SetOriginCaller(depositor)
	mxstocks.Approve(cross(cur), "mAAPL", vaultAddr(), 3_000_000) // approvals have no cooldown
	Deposit(cross(cur), id, 3_000_000, 700)
	uassert.Equal(t, int64(7_540_000), ShareBalanceOf(id, depositor))
	uassert.Equal(t, int64(460_000), ShareBalanceOf(id, creator))
	uassert.Equal(t, int64(8_000_000), BasketSupply(id))
	assertInt64s(t, "holdings", []int64{8_000_000}, BasketHoldings(id))

	// DepositBest carries the same guard, checked before any balance is
	// read.
	testing.SetOriginCaller(creator)
	SetDepositFee(cross(cur), id, 900)
	testing.SetOriginCaller(depositor)
	uassert.AbortsContains(t, cur, "exceeds maxFeeBps", func() {
		DepositBest(cross(cur), id, 0)
	})
	uassert.Equal(t, int64(8_000_000), BasketSupply(id))
}

func TestLeaderboardWindowAndRowCap(cur realm, t *testing.T) {
	// 25 baskets, every one with deposits: the five oldest take ten
	// deposits each (they would top a global ranking), the newest
	// twenty take one each. The leaderboard must be built from the
	// newest maxHomeBaskets baskets only and show at most
	// maxLeaderboardRows of them, so the old heavyweights never appear.
	alice := testutils.TestAddress("lbwalice")
	bob := testutils.TestAddress("lbwbob")

	testing.SetOriginCaller(alice)
	oldIDs := make([]uint64, 0, 5)
	for i := 0; i < 5; i++ {
		letter := string(rune('A' + i))
		id := CreateBasket(cross(cur), "Leaderboard Old "+letter, "LO"+letter,
			mxstocks.TokenKey("mAAPL")+":1000000",
		)
		oldIDs = append(oldIDs, id)
	}
	claim(cur, t, alice, "mAAPL", 50_000_000)
	for _, id := range oldIDs {
		for i := 0; i < 10; i++ {
			Deposit(cross(cur), id, 1_000_000, 0)
		}
	}

	testing.SetOriginCaller(bob)
	newIDs := make([]uint64, 0, maxHomeBaskets)
	for i := 0; i < maxHomeBaskets; i++ {
		letter := string(rune('A' + i))
		id := CreateBasket(cross(cur), "Leaderboard New "+letter, "LN"+letter,
			mxstocks.TokenKey("mAAPL")+":1000000",
		)
		newIDs = append(newIDs, id)
	}
	claim(cur, t, bob, "mAAPL", 20_000_000)
	for _, id := range newIDs {
		Deposit(cross(cur), id, 1_000_000, 0)
	}

	home := Render("")
	start := strings.Index(home, "## Leaderboard")
	end := strings.Index(home, "## Recent activity")
	uassert.True(t, start >= 0 && end > start, "home should have a leaderboard")
	lb := home[start:end]

	// The window's candidates are exactly the twenty newest baskets,
	// all with one deposit: the table shows maxLeaderboardRows of them.
	uassert.Equal(t, maxLeaderboardRows, strings.Count(lb, "](/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/baskets:"))
	uassert.True(t, strings.Contains(lb, "Showing the top 10 of 20 ranked baskets."),
		"the page should state the leaderboard truncation")

	// The five old baskets (10 deposits each) must be off the page:
	// outside the newest-20 list window and outside the leaderboard.
	for _, letter := range []string{"A", "B", "C", "D", "E"} {
		uassert.False(t, strings.Contains(home, "LO"+letter),
			"old heavy basket "+letter+" must not appear")
	}

	// On full ties (one deposit, one whole share each) the window's
	// oldest basket ranks first; the row cap drops the window's newest.
	uassert.True(t, strings.Contains(lb, "LNA"), "the window's oldest basket ranks first on ties")
	uassert.False(t, strings.Contains(lb, "LNT"), "rows past the cap must be off the leaderboard")
	uassert.True(t, strings.Contains(home, "LNT"), "the newest basket is still listed above")
}
