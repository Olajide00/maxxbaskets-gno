package baskets

import (
	"strconv"
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/r/g1l0l20c08prslvewmhqe6ngmyvdndu37e6akkp6/mxstocks"
)

// TestFiveActStory is the end-to-end story of one basket, in five acts:
// creation, the first deposit, a second deposit at the live pro-rata
// price, shares circulating as an ordinary GRC20 token, and full
// redemption back to zero — followed by the coda, a rebirth deposit
// priced by the original units table again. Every amount divides
// exactly (every units value is a multiple of 5_000_000 and every share
// amount a multiple of 500_000), so every assertion is an exact
// expected value; the rounding paths themselves are covered by the unit
// tests. What the story proves is that the pieces compose: faucets,
// approvals, mints, pulls, share transfers, redemptions, token
// conservation, and the web pages.
func TestFiveActStory(cur realm, t *testing.T) {
	founder := testutils.TestAddress("story-founder")
	alice := testutils.TestAddress("story-alice")
	bob := testutils.TestAddress("story-bob")
	carol := testutils.TestAddress("story-carol")

	// The cast's tokens: seven constituents, every units value a
	// multiple of 5_000_000 so each act's pro-rata amounts are exact.
	symbols := []string{"mAAPL", "mMSFT", "mNVDA", "mGOOGL", "mAMZN", "mMETA", "mTSLA"}
	units := []int64{
		50_000_000, 40_000_000, 60_000_000, 35_000_000,
		45_000_000, 30_000_000, 25_000_000,
	}
	const faucet = 1_000_000_000 // one mxstocks faucet claim per symbol

	mix := make([]string, len(symbols))
	for i, s := range symbols {
		mix[i] = mxstocks.TokenKey(s) + ":" + strconv.FormatInt(units[i], 10)
	}
	// expectedHoldings returns the tracked holdings that sharesRaw
	// whole-share units of backing must look like, given the units
	// table (exact for every amount in this story).
	expectedHoldings := func(sharesRaw int64) []int64 {
		out := make([]int64, len(units))
		for i, u := range units {
			out[i] = u * sharesRaw / 1_000_000
		}
		return out
	}
	bal := func(user address, symbol string) int64 {
		return mxstocks.BalanceOf(symbol, user)
	}
	id := uint64(0) // set in Act I
	holds := func() []int64 { return BasketHoldings(id) }
	// ----- Act I: the founder creates the basket ---------------------

	testing.SetOriginCaller(founder)
	id = CreateBasket(cross(cur), "Magnificent Seven", "STORY", mix...)

	uassert.Equal(t, "Magnificent Seven", BasketName(id))
	uassert.Equal(t, "STORY", BasketSymbol(id))
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.Equal(t, 0, len(holds()), "holdings are nil before the first deposit")

	page := Render(strconv.FormatUint(id, 10))
	uassert.True(t, strings.Contains(page, "Magnificent Seven"), "page should show the name")
	for _, s := range symbols {
		uassert.True(t, strings.Contains(page, s), "page should show "+s)
	}
	last := activity[len(activity)-1]
	uassert.Equal(t, "CreateBasket", last.Kind)
	uassert.Equal(t, founder.String(), last.Actor.String())

	// ----- Act II: alice deposits the first 5 shares ------------------

	for i, s := range symbols {
		claim(cur, t, alice, s, 5*units[i])
	}
	Deposit(cross(cur), id, 5_000_000, 0)

	uassert.Equal(t, int64(5_000_000), BasketSupply(id))
	uassert.Equal(t, int64(5_000_000), ShareBalanceOf(id, alice))
	assertInt64s(t, "holdings", expectedHoldings(5_000_000), holds())
	for i, s := range symbols {
		uassert.Equal(t, faucet-5*units[i], bal(alice, s))
		uassert.Equal(t, int64(0), mxstocks.Allowance(s, alice, vaultAddr()),
			"the exact-pull approval should be consumed")
	}

	// ----- Act III: bob deposits 3 more at the live price -------------

	for i, s := range symbols {
		claim(cur, t, bob, s, 3*units[i])
	}
	Deposit(cross(cur), id, 3_000_000, 0)

	uassert.Equal(t, int64(8_000_000), BasketSupply(id))
	uassert.Equal(t, int64(3_000_000), ShareBalanceOf(id, bob))
	assertInt64s(t, "holdings", expectedHoldings(8_000_000), holds())
	for i, s := range symbols {
		uassert.Equal(t, faucet-5*units[i], bal(alice, s), "alice must be untouched")
	}

	// ----- Act IV: the share token circulates --------------------------

	testing.SetOriginCaller(alice)
	ApproveShares(cross(cur), id, bob, 1_500_000)
	testing.SetOriginCaller(bob)
	TransferFromShares(cross(cur), id, alice, bob, 1_000_000)

	uassert.Equal(t, int64(4_000_000), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(4_000_000), ShareBalanceOf(id, bob))
	uassert.Equal(t, int64(500_000), ShareAllowance(id, alice, bob))

	// ----- Act V: full redemption, then the rebirth --------------------

	testing.SetOriginCaller(bob)
	Redeem(cross(cur), id, 1_500_000) // leaves 6.5 shares
	uassert.Equal(t, int64(6_500_000), BasketSupply(id))
	assertInt64s(t, "holdings", expectedHoldings(6_500_000), holds())

	testing.SetOriginCaller(alice)
	Redeem(cross(cur), id, 4_000_000) // leaves 2.5 shares
	uassert.Equal(t, int64(2_500_000), BasketSupply(id))
	assertInt64s(t, "holdings", expectedHoldings(2_500_000), holds())

	testing.SetOriginCaller(bob)
	Redeem(cross(cur), id, 2_500_000) // to exactly zero; holdings reset
	uassert.Equal(t, int64(0), BasketSupply(id))
	uassert.Equal(t, 0, len(holds()), "holdings reset when the supply hits zero")
	uassert.Equal(t, int64(0), ShareBalanceOf(id, alice))
	uassert.Equal(t, int64(0), ShareBalanceOf(id, bob))

	// The rebirth: carol deposits one share at the units-table price.
	for i, s := range symbols {
		claim(cur, t, carol, s, units[i])
	}
	Deposit(cross(cur), id, 1_000_000, 0)
	uassert.Equal(t, int64(1_000_000), BasketSupply(id))
	uassert.Equal(t, int64(1_000_000), ShareBalanceOf(id, carol))
	assertInt64s(t, "holdings", expectedHoldings(1_000_000), holds())

	// Token conservation across the whole story: user balances plus the
	// vault hold exactly what the faucets minted, and each actor's
	// balance is its exact net position.
	for i, s := range symbols {
		uassert.Equal(t, faucet-units[i], bal(alice, s), "alice "+s)
		uassert.Equal(t, faucet+units[i], bal(bob, s), "bob "+s)
		uassert.Equal(t, faucet-units[i], bal(carol, s), "carol "+s)
		total := bal(alice, s) + bal(bob, s) + bal(carol, s) + holds()[i]
		uassert.Equal(t, int64(3*faucet), total, "conservation "+s)
	}

	// The pages tell the same story: the basket is back, priced at its
	// units table again, with the rebirth in the activity feed.
	home := Render("")
	uassert.True(t, strings.Contains(home, "STORY"), "home should list the basket")
	uassert.True(t, strings.Contains(home, "1.000000"), "home should show the reborn supply")
	last = activity[len(activity)-1]
	uassert.Equal(t, "Deposit", last.Kind)
	uassert.Equal(t, carol.String(), last.Actor.String())
	uassert.Equal(t, int64(1_000_000), last.Shares)
}
