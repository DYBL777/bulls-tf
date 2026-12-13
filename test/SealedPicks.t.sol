// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";

/// @notice Sealed picks (0.5.0): a ticket is bought with a hash of its pick, opened after picks
///         close, and a ticket still sealed at settlement loses. Ranking is checked against a plain
///         reference over mixed fields: opened, sealed, free.
contract SealedPicksTest is Base {
    uint256 internal constant PX = 300_000;

    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.totalDraws = 24;
        p.minField = 34;
        p.maxPerWallet = 20;
        p.l = BullsTF.FreeRules({ freeMax: 1, freeFrom: 11, freeStep: 0 });
    }

    function setUp() public override {
        super.setUp();
        _start();
    }

    function _closeOfPicks() internal {
        (, , uint256 slot, , , ) = g.epochInfo(g.currentEpoch());
        vm.warp(slot - g.PICK_CUTOFF());
    }

    function _open(address w, uint256 id, uint256 pred, bytes32 secret) internal {
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = pred; ss[0] = secret;
        vm.prank(w);
        g.reveal(ids, ps, ss);
    }

    function _sealedBuy(uint256 i, uint256 pred) internal returns (uint256 id, bytes32 secret) {
        address w = _wallet(i);
        usdc.mint(w, g.quoteTicket(w));
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        vm.prank(w);
        (id, secret) = _tbSealed(pred);
    }

    // ── Sealing and opening ───────────────────────────────────────────────────

    function test_aSealedTicketHasNoPickUntilItIsOpened() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX);
        assertEq(g.pickOf(id), 0);
        assertEq(g.revealedIn(1), 0);
        _open(_wallet(1), id, PX, s);
        assertEq(g.pickOf(id), PX);
        assertEq(g.revealedIn(1), 1);
        assertEq(g.bucketSize(1, PX), 1);
    }

    function test_theWrongSecretOrPredictionDoesNotOpen() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = PX; ss[0] = bytes32(uint256(s) + 1);
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.BadReveal.selector);
        g.reveal(ids, ps, ss);
        ps[0] = PX + 1; ss[0] = s;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.BadReveal.selector);
        g.reveal(ids, ps, ss);
    }

    function test_onlyTheBuyerOpensBeforePicksClose_anyoneAfter() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = PX; ss[0] = s;
        vm.prank(_wallet(2));
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.reveal(ids, ps, ss);
        _closeOfPicks();
        vm.prank(_wallet(2));
        g.reveal(ids, ps, ss);
        assertEq(g.pickOf(id), PX);
    }

    function test_aSecondOpeningIsSkipped() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX);
        _open(_wallet(1), id, PX, s);
        _open(_wallet(1), id, PX, s);
        assertEq(g.revealedIn(1), 1);
        assertEq(g.bucketSize(1, PX), 1);
    }

    function test_noOpeningDuringASettlementThatSpansCalls() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX);
        // 40 tickets parked at the prediction ceiling, far from the price: the walk needs more
        // than one call, and the draw is between calls when the opening is tried.
        for (uint256 i = 2; i <= 41; i++) _buy(i, g.MAX_PREDICTION() - i);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, vm.getBlockTimestamp());
        vm.warp(slot + g.REVEAL_GRACE());
        g.settleDraw(rid);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.SETTLING), "the walk spans calls");
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = PX; ss[0] = s;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.reveal(ids, ps, ss);
        // Without the guard the ticket would be filed into a walk already counting, and the
        // tickets could then claim more than was set aside.
        _finishWalk();
        uint256 owedByTickets;
        for (uint256 t = 1; t <= g.ticketCount(); t++) { (, uint256 prize) = g.tierOf(t); owedByTickets += prize; }
        assertEq(g.prizesOwed(), owedByTickets, "what tickets can claim is what is owed");
        _assertBooks();
    }

    function test_noOpeningOnceSettlementHasStarted() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX);
        for (uint256 i = 2; i <= 40; i++) _buy(i, PX + i);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, vm.getBlockTimestamp());
        vm.warp(slot + g.REVEAL_GRACE());
        g.settleDraw(rid);
        _finishWalk();
        // The draw has moved on: the ticket belongs to an older epoch.
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = PX; ss[0] = s;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.BadReveal.selector);
        g.reveal(ids, ps, ss);
    }

    function test_aZeroSealBuysInTheOpenAtTheLastOpenedPick() public {
        uint256 first = _buy(1, PX + 5);
        for (uint256 i = 2; i <= 35; i++) _buy(i, PX + i);
        _settleAt(int256(PX) * 1e6);
        usdc.mint(_wallet(1), g.quoteTicket(_wallet(1)));
        vm.prank(_wallet(1));
        uint256 again = _tb(0);
        assertEq(g.pickOf(again), PX + 5);
        assertEq(g.pickOf(first), PX + 5);
    }

    function test_aLaterSealedPickDoesNotLoseTheLastOpenedOneToAnEarlierTicket() public {
        // Wallet 1 holds ids a < b. Opening b first, then a, must leave b's pick as the last one.
        address w = _wallet(1);
        usdc.mint(w, 1_000 * U);
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        vm.prank(w);
        (uint256 a, bytes32 sa) = _tbSealed(PX + 1);
        vm.prank(w);
        (uint256 b, bytes32 sb) = _tbSealed(PX + 2);
        _open(w, b, PX + 2, sb);
        _open(w, a, PX + 1, sa);
        (, , , , uint32 lastBucket, uint32 lastPickId, , , ) = g.players(w);
        assertEq(lastBucket, PX + 2);
        assertEq(lastPickId, b);
    }

    // ── Unopened tickets ──────────────────────────────────────────────────────

    function test_aDrawNobodyOpenedIsRefunded() public {
        for (uint256 i = 1; i <= 40; i++) _sealedBuy(i, PX + i);
        uint256 slot = _slot();
        vm.warp(slot);
        // Nothing opened yet: the keeper gets its grace before the draw can be refunded.
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.settleDraw(0);
        vm.warp(slot + g.REVEAL_GRACE());
        g.settleDraw(0);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
        _settleIds(1, 40);
        _assertBooks();
    }

    function test_anUnopenedTicketCountsInTheFieldAndLoses() public {
        // 40 tickets; the one exactly at the price is never opened.
        (uint256 lost, ) = _sealedBuy(1, PX);
        for (uint256 i = 2; i <= 40; i++) _buy(i, PX + i);
        _settleAt(int256(PX) * 1e6);
        (uint256 tier, uint256 prize) = g.tierOf(lost);
        assertEq(tier, 3);
        assertEq(prize, 0);
        _settleIds(1, 40);
        _assertBooks();
    }

    function test_shortTiersReturnTheirMoneyToThePot() public {
        // 100 paid tickets; only 3 opened. The tiers ask for more winners than that, so the
        // short tiers pay nothing and what they would have paid goes back to the pot.
        BullsSettings.Params memory p = _params();
        p.minField = 100;
        g = _deploy(p);
        _start();
        for (uint256 i = 1; i <= 97; i++) _sealedBuy(i, PX + i);
        _buy(98, PX + 1_000);
        _buy(99, PX + 2_000);
        _buy(100, PX + 3_000);
        uint256 potBefore = g.prizePot();
        _settleAt(int256(PX) * 1e6);
        uint256 owedNow = g.prizesOwed();
        uint256 expected;
        for (uint256 id = 98; id <= 100; id++) {
            (, uint256 prize) = g.tierOf(id);
            expected += prize;
        }
        assertEq(owedNow, expected, "only the filled places stay owed");
        assertGt(g.prizePot(), potBefore - owedNow - 1, "the unfilled money is back in the pot");
        _settleIds(1, 100);
        _assertBooks();
    }

    // ── Settlement waits for the opening (F1) ─────────────────────────────────

    /// @dev 500 sealed tickets, 300 opened by the slot: nobody may settle until the rest are
    ///      opened or REVEAL_GRACE has passed, so the keeper's 200 still to open are not lost.
    function test_settlementWaitsWhileTicketsAreStillSealed() public {
        bytes32[] memory secrets = new bytes32[](501);
        uint256[] memory idsOf = new uint256[](501);
        for (uint256 i = 1; i <= 500; i++) (idsOf[i], secrets[i]) = _sealedBuy(i, PX + i);
        _closeOfPicks();
        for (uint256 i = 1; i <= 300; i++) _open(address(this), idsOf[i], PX + i, secrets[i]);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, vm.getBlockTimestamp());
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.settleDraw(rid);
        vm.warp(slot + g.REVEAL_GRACE() - 1);
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.settleDraw(rid);
        // The keeper finishes inside the grace, and the draw settles at once.
        for (uint256 i = 301; i <= 500; i++) _open(address(this), idsOf[i], PX + i, secrets[i]);
        assertEq(g.revealedIn(1), 500);
        g.settleDraw(rid);
        _finishWalk();
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        _settleIds(1, 500);
        _assertBooks();
    }

    function test_aFullyOpenedDrawSettlesAtTheSlot() public {
        for (uint256 i = 1; i <= 40; i++) _buy(i, PX + i);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, vm.getBlockTimestamp());
        g.settleDraw(rid);
        _finishWalk();
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
    }

    function test_afterTheGraceAStillSealedTicketLoses() public {
        (uint256 sealedId, ) = _sealedBuy(1, PX);
        for (uint256 i = 2; i <= 40; i++) _buy(i, PX + i);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, vm.getBlockTimestamp());
        vm.warp(slot + g.REVEAL_GRACE());
        g.settleDraw(rid);
        _finishWalk();
        (uint256 tier, uint256 prize) = g.tierOf(sealedId);
        assertEq(tier, 3);
        assertEq(prize, 0);
        _settleIds(1, 40);
        _assertBooks();
    }

    function test_anUnderMinimumDrawIsRefundedAtTheSlot() public {
        for (uint256 i = 1; i <= 10; i++) _sealedBuy(i, PX + i);
        vm.warp(_slot());
        g.settleDraw(0);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
    }

    // ── The closing draw sweeps its short tiers over every paid ticket of the season ──

    function _toLastDraw() internal {
        while (g.currentDraw() < g.TOTAL_DRAWS()) {
            for (uint256 i = 1; i <= 40; i++) _buy(i, PX + i);
            _settleAt(int256(PX) * 1e6);
            _settleIds(g.ticketCount() - 39, g.ticketCount());
        }
    }

    function test_theClosingDrawSweepsShortTiersOverTheSeason() public {
        _toLastDraw();
        uint256 first = g.ticketCount() + 1;
        // 100 paid tickets in the last draw (tiers of 1, 3 and 6 winners); only 3 opened, so tier
        // one finds its winner, tier two finds 2 of 3 and tier three none.
        for (uint256 i = 1; i <= 97; i++) _sealedBuy(i, PX + 100 + i);
        _buy(98, PX);
        _buy(99, PX + 1);
        _buy(100, PX + 2);
        uint256 benBefore = g.beneficiaryOwed();
        uint256 potBefore = g.prizePot();
        _settleAt(int256(PX) * 1e6);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        // The winners found keep the prize their tier was sized at: the three tiers' prizes times
        // their full counts still add up to what the draw was sized to, less rounding, so no lone
        // opener takes the pot.
        (, , , , , uint256[3] memory ph) = g.epochInfo(g.currentEpoch());
        uint256 sized = ph[0] + 3 * ph[1] + 6 * ph[2];
        assertLe(sized, g.lastPaidAmount(), "tiers sized from the draw's amount");
        assertGt(sized + 20, g.lastPaidAmount(), "less rounding only");
        uint256 paidToWinners;
        for (uint256 id = first; id <= g.ticketCount(); id++) {
            (, uint256 prize) = g.tierOf(id);
            paidToWinners += prize;
        }
        assertEq(paidToWinners, ph[0] + 2 * ph[1], "the three found winners' own prizes");
        // What tiers two and three did not pay is swept over every paid ticket of the season, and
        // the beneficiary gets the rounding of the sweep and of the closing draw only.
        uint256 sold = g.totalTicketsSold();
        uint256 unfilled = ph[1] + ph[2] * 6;
        assertEq(g.sweepRate(), unfilled / sold, "sweep rate");
        assertEq(g.sweepPool(), (unfilled / sold) * sold, "sweep pool");
        uint256 toBeneficiary = g.beneficiaryOwed() - benBefore;
        assertEq(paidToWinners + g.sweepPool() + toBeneficiary, potBefore, "the pot all went out");
        assertLt(toBeneficiary, sold + 10, "only rounding to the beneficiary");
        // A wallet that played every draw collects the sweep on all its paid tickets.
        _settleIds(first, g.ticketCount());
        uint256 bal = usdc.balanceOf(_wallet(1));
        vm.prank(_wallet(1));
        g.claimSweep();
        assertEq(usdc.balanceOf(_wallet(1)) - bal, g.sweepRate() * g.TOTAL_DRAWS(), "one ticket a draw");
        _assertBooks();
    }

    function test_aShortTierBeforeTheLastStillReturnsToThePot() public {
        uint256 first = g.ticketCount() + 1;
        for (uint256 i = 1; i <= 37; i++) _sealedBuy(i, PX + 100 + i);
        _buy(38, PX);
        _buy(39, PX + 1);
        _buy(40, PX + 2);
        uint256 benBefore = g.beneficiaryOwed();
        _settleAt(int256(PX) * 1e6);
        assertEq(g.beneficiaryOwed(), benBefore, "nothing to the beneficiary mid-season");
        _settleIds(first, g.ticketCount());
        _assertBooks();
    }

    /// @dev Distance-then-below-then-id ordering, computed the long way over every opened
    ///      ticket: a ticket's rank is the number of opened tickets that beat it.
    function _beats(uint256 pa, uint256 ia, uint256 pb, uint256 ib, uint256 price) internal view returns (bool) {
        uint256 step = g.PRICE_STEP();
        uint256 va = pa * step; uint256 vb = pb * step;
        uint256 da = va > price ? va - price : price - va;
        uint256 db = vb > price ? vb - price : price - vb;
        if (da != db) return da < db;
        if (pa != pb) return pa < pb;
        return ia < ib;
    }

    function _checkAgainstReference(uint256 firstId, uint256 lastId, uint256 paidField, uint256 price) internal view {
        uint256[3] memory c = g.winnerCounts(paidField);
        uint256 k0 = c[0];
        uint256 k1 = c[0] + c[1];
        uint256 k2 = k1 + c[2];
        for (uint256 id = firstId; id <= lastId; id++) {
            uint256 pa = g.pickOf(id);
            (uint256 tier, ) = g.tierOf(id);
            if (pa == 0) { assertEq(tier, 3, "unopened loses"); continue; }
            uint256 rank = 1;
            for (uint256 j = firstId; j <= lastId; j++) {
                if (j == id) continue;
                uint256 pb = g.pickOf(j);
                if (pb != 0 && _beats(pb, j, pa, id, price)) rank++;
            }
            uint256 want = rank <= k0 ? 0 : rank <= k1 ? 1 : rank <= k2 ? 2 : 3;
            assertEq(tier, want, "tier matches the reference rank");
        }
    }

    function _mixedField(uint256 seed, uint256 n) internal returns (uint256 paid) {
        // Many ties: predictions in a narrow band. Some tickets stay sealed.
        for (uint256 i = 1; i <= n; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            uint256 pred = PX - 6 + r % 13;
            if (r % 7 == 0) {
                _sealedBuy(i, pred);                       // never opened
            } else {
                _buy(i, pred);
            }
        }
        paid = n;
    }

    function _runMixed(uint256 seed, uint256 n, int256 answer) internal {
        uint256 paid = _mixedField(seed, n);
        _settleAt(answer);
        (, , , , uint256 price, ) = g.epochInfo(1);
        _checkAgainstReference(1, g.ticketCount(), paid, price);
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    function test_mixedFieldMatchesTheReference_atTheCentre() public {
        _runMixed(1, 120, int256(PX) * 1e6);
    }

    function test_mixedFieldMatchesTheReference_offTheBand() public {
        _runMixed(2, 150, int256(PX + 40) * 1e6);
    }

    function test_mixedFieldMatchesTheReference_belowTheBand() public {
        _runMixed(3, 90, int256(PX - 40) * 1e6);
    }

    function test_mixedFieldMatchesTheReference_manySeeds() public {
        for (uint256 s = 10; s < 14; s++) {
            g = _deploy(_params());
            _start();
            _runMixed(s, 60 + s * 3, int256(PX - 3 + s % 7) * 1e6);
        }
    }

    function test_theTieInsideABucketGoesByTicketId() public {
        // Three tickets at the price: with 36 paid, tier one holds 1, tier two 1, tier three 2.
        uint256 a = _buy(1, PX);
        uint256 b = _buy(2, PX);
        uint256 c = _buy(3, PX);
        for (uint256 i = 4; i <= 36; i++) _buy(i, PX + 2_000 + i);
        _settleAt(int256(PX) * 1e6);
        (uint256 ta, ) = g.tierOf(a);
        (uint256 tb, ) = g.tierOf(b);
        (uint256 tc, ) = g.tierOf(c);
        assertEq(ta, 0);
        assertEq(tb, 1);
        assertEq(tc, 2);
    }

    function test_theWalkFindsTheLinesWhenTheOpenedFieldIsSparse() public {
        // 100 paid, 40 opened, spread widely: a large share of the walk's range is empty.
        BullsSettings.Params memory p = _params();
        p.minField = 100;
        g = _deploy(p);
        _start();
        for (uint256 i = 1; i <= 60; i++) _sealedBuy(i, PX + i);
        for (uint256 i = 61; i <= 100; i++) _buy(i, PX + (i - 60) * 700);
        _settleAt(int256(PX) * 1e6);
        _checkAgainstReference(1, g.ticketCount(), 100, PX * 1e6);
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    /// @dev A draw that fills short is sized as if full and returns the unpaid tier money to the
    ///      pot. Draw 2 is then sized a little larger, by the pot it gained and no more.
    function _twoDraws(bool shortFirst) internal returns (uint256 amount2) {
        BullsSettings.Params memory p = _params();
        p.minField = 100;
        g = _deploy(p);
        _start();
        for (uint256 i = 1; i <= 100; i++) {
            if (shortFirst && i <= 97) _sealedBuy(i, PX + i); else _buy(i, PX + i);
        }
        _settleAt(int256(PX) * 1e6);
        _settleIds(1, g.ticketCount());
        for (uint256 i = 1; i <= 100; i++) _buy(i, PX + i);
        _settleAt(int256(PX) * 1e6);
        _assertBooks();
        amount2 = g.lastPaidAmount();
    }

    function test_aShortDrawMovesTheNextDrawsSizeOnlyByTheReturnedPot() public {
        uint256 a = _twoDraws(false);
        uint256 b = _twoDraws(true);
        assertGe(b, a);
        assertLt(b - a, 1 * U, "only the returned pot moves it");
    }

    // ── A buy names its epoch; a lock has a size limit ────────────────────────

    function test_theEpochHelperReadsCurrentEpoch() public {
        assertEq(_ep(), g.currentEpoch());
        for (uint256 i = 1; i <= 40; i++) _buy(i, PX + i);
        _settleAt(int256(PX) * 1e6);
        assertEq(g.currentEpoch(), 2);
        assertEq(_ep(), g.currentEpoch());
    }

    /// @dev A buy made for draw 1 that lands after draw 1 has settled is refused, not taken into
    ///      draw 2.
    function test_aBuyNamingASettledDrawIsRefused() public {
        for (uint256 i = 1; i <= 40; i++) _buy(i, PX + i);
        address w = _wallet(500);
        _fund(w, g.TICKET_PRICE());
        uint256 madeFor = g.currentEpoch();
        bytes32 seal = _sealFor(w, PX + 50, keccak256("late"));
        _settleAt(int256(PX) * 1e6);
        assertEq(g.currentEpoch(), madeFor + 1);
        uint256 sold = g.ticketCount();
        vm.prank(w);
        vm.expectRevert(BullsTF.PicksClosed.selector);
        g.buyTicket(madeFor, seal, "", bytes32(0), "");
        assertEq(g.ticketCount(), sold);
        assertEq(usdc.balanceOf(w), g.TICKET_PRICE());
        // Named for the open epoch, the same buy goes through.
        vm.prank(w);
        g.buyTicket(madeFor + 1, seal, "", bytes32(0), "");
        assertEq(g.ticketCount(), sold + 1);
    }

    /// @dev A refunded draw reruns as a new epoch: a buy made for the refunded one is refused too.
    function test_aBuyNamingARefundedEpochIsRefused() public {
        for (uint256 i = 1; i <= 10; i++) _sealedBuy(i, PX + i);
        address w = _wallet(500);
        _fund(w, g.TICKET_PRICE());
        uint256 madeFor = g.currentEpoch();
        vm.warp(_slot());
        g.settleDraw(0);
        assertEq(g.currentDraw(), 1);
        assertEq(g.currentEpoch(), madeFor + 1);
        vm.prank(w);
        vm.expectRevert(BullsTF.PicksClosed.selector);
        g.buyTicket(madeFor, _sealFor(w, PX, keccak256("r")), "", bytes32(0), "");
    }

    function test_aBuyNamingALaterEpochIsRefused() public {
        address w = _wallet(500);
        _fund(w, g.TICKET_PRICE());
        uint256 ep = g.currentEpoch();
        vm.prank(w);
        vm.expectRevert(BullsTF.PicksClosed.selector);
        g.buyTicket(ep + 1, _sealFor(w, PX, keccak256("f")), "", bytes32(0), "");
        vm.prank(w);
        vm.expectRevert(BullsTF.PicksClosed.selector);
        g.buyTicketWithWinnings(ep + 1, _sealFor(w, PX, keccak256("f")), "", bytes32(0), "");
    }

    /// @dev Lists of different lengths are refused as a whole, not read short or long.
    function test_revealListsOfDifferentLengthsAreRefused() public {
        (uint256 id, bytes32 s) = _sealedBuy(1, PX + 1);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](2);
        bytes32[] memory ss = new bytes32[](1);
        (ids[0], ps[0], ps[1], ss[0]) = (id, PX + 1, PX + 2, s);
        vm.expectRevert(BullsTF.BadReveal.selector);
        g.reveal(ids, ps, ss);
        uint256[] memory shortPs = new uint256[](1);
        bytes32[] memory noSs = new bytes32[](0);
        shortPs[0] = PX + 1;
        vm.expectRevert(BullsTF.BadReveal.selector);
        g.reveal(ids, shortPs, noSs);
    }

    function test_aLockOverTheLimitIsRefused() public {
        uint256 max = g.MAX_LOCK_BYTES();
        assertEq(max, 1_024);
        address w = _wallet(500);
        _fund(w, 3 * g.TICKET_PRICE());
        uint256 ep = g.currentEpoch();
        vm.prank(w);
        vm.expectRevert(BullsTF.LockTooLong.selector);
        g.buyTicket(ep, keccak256("a"), new bytes(max + 1), bytes32(0), "");
        vm.prank(w);
        vm.expectRevert(BullsTF.LockTooLong.selector);
        g.buyTicket(ep, keccak256("a"), new bytes(10), keccak256("b"), new bytes(max + 1));
        vm.prank(w);
        g.buyTicket(ep, keccak256("a"), new bytes(max), keccak256("b"), new bytes(max));
        assertEq(g.ticketCount(), 1);
    }
}
