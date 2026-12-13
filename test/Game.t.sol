// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {SeasonArc} from "season-arc/SeasonArc.sol";

/// @notice The season framework end to end: schedule, buying, sizing, claims, cancellation,
///         treasury, ownership.
contract GameTest is Base {
    /// @dev Seats `n` tickets from wallets base..base+n-1, predictions spread over a dollar.
    function _fill(uint256 n, uint256 walletBase) internal {
        for (uint256 i; i < n; i++) _buy(walletBase + i, 299_950 + (i * 7) % 100);
    }

    function _draw(uint256 n, uint256 walletBase) internal {
        _fill(n, walletBase);
        _settleAt(P0);
    }

    // ── Start and schedule ────────────────────────────────────────────────────

    function test_onlyTheOwnerStartsAndOnlyOnce() public {
        vm.expectRevert("Ownable: caller is not the owner");
        g.startGame(vm.getBlockTimestamp() + 3 days);
        _start();
        vm.prank(owner);
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.startGame(vm.getBlockTimestamp() + 3 days);
    }

    function test_theFirstSlotMustLeaveAFullWindowAndBeWithinThirtyDays() public {
        vm.startPrank(owner);
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.startGame(vm.getBlockTimestamp() + 48 hours - 1);
        vm.expectRevert(BullsTF.BadSetting.selector);
        g.startGame(vm.getBlockTimestamp() + 30 days + 1);
        // Exactly thirty days is inside the bound.
        uint256 snap = vm.snapshotState();
        g.startGame(vm.getBlockTimestamp() + 30 days);
        assertEq(_slot(), vm.getBlockTimestamp() + 30 days);
        vm.revertToState(snap);
        g.startGame(vm.getBlockTimestamp() + 48 hours);
        vm.stopPrank();
    }

    function _unclaimedOf(address w) internal view returns (uint256 u) {
        (, , , , , , , , u) = g.players(w);
    }

    function test_aPrizeIsClaimedOnceAndASecondClaimIsRefused() public {
        _start();
        for (uint256 i; i < 100; i++) _buy(i, 300_000 + i);
        _settleAt(P0);
        _settleIds(1, 100);
        address w = _wallet(0);
        uint256 unclaimed = _unclaimedOf(w);
        assertGt(unclaimed, 0, "the ticket on the price won");
        uint256 before = usdc.balanceOf(w);
        vm.prank(w);
        g.claimPrize();
        assertEq(usdc.balanceOf(w), before + unclaimed);
        assertEq(_unclaimedOf(w), 0);
        vm.prank(w);
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimPrize();
        assertEq(usdc.balanceOf(w), before + unclaimed, "paid once");
        _assertBooks();
    }

    function test_picksCloseADayBeforeTheSlot() public {
        _start();
        uint256 slot = _slot();
        assertEq(g.picksCloseAt(), slot - 24 hours);
        vm.warp(slot - 24 hours - 1);
        _buy(1, 300_000);
        vm.warp(slot - 24 hours);
        vm.expectRevert(BullsTF.PicksClosed.selector);
        vm.prank(_wallet(1));
        _tb(300_000);
    }

    function test_aDrawCannotSettleBeforeItsSlot() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot() - 1);
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.settleDraw(1);
    }

    function test_aPromptSettleOpensTheNextDrawOneIntervalLater() public {
        _start();
        uint256 s1 = _slot();
        _draw(100, 0);
        assertEq(_slot(), s1 + 72 hours);
        assertEq(g.currentDraw(), 2);
    }

    function test_aLateSettleSkipsToTheFirstSlotWithAFullWindow() public {
        _start();
        uint256 s1 = _slot();
        _fill(100, 0);
        vm.warp(s1 + 25 hours);                 // next slot s1+72h leaves 47h: too short
        _settleAt(P0);
        assertEq(_slot(), s1 + 144 hours, "skips one slot, stays on the grid");
    }

    function test_theSlotIsFixedWhenTheDrawOpens() public {
        _start();
        uint256 s1 = _slot();
        _fill(100, 0);
        vm.warp(s1 + 10 days);
        (, , uint256 slot, , , ) = g.epochInfo(1);
        assertEq(slot, s1, "a late settlement does not move the draw");
    }

    // ── Buying ────────────────────────────────────────────────────────────────

    function test_buyingBeforeTheStartIsRefused() public {
        _fund(_wallet(1), 100 * U);
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.WrongPhase.selector);
        _tb(300_000);
    }

    function test_predictionBounds() public {
        _start();
        _fund(_wallet(1), 100 * U);
        _fund(_wallet(2), 100 * U);
        uint256 max = g.MAX_PREDICTION();
        // A zero seal needs a last pick to reuse; none yet.
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.BadPrediction.selector);
        _tb(0);
        // A seal hides its prediction, so a prediction above the ceiling is refused when opened.
        vm.prank(_wallet(1));
        (uint256 id, bytes32 secret) = _tbSealed(max + 1);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = max + 1; ss[0] = secret;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.BadPrediction.selector);
        g.reveal(ids, ps, ss);
        // A pick of zero reads as no pick, so the scan could not find it and the draw could not
        // settle: it is refused when opened.
        _fund(_wallet(3), 100 * U);
        vm.prank(_wallet(3));
        (ids[0], ss[0]) = _tbSealed(0);
        ps[0] = 0;
        vm.prank(_wallet(3));
        vm.expectRevert(BullsTF.BadPrediction.selector);
        g.reveal(ids, ps, ss);
        vm.prank(_wallet(2));
        _tb(max);
    }

    function test_aStandingPredictionIsReusedByZero() public {
        _start();
        _buy(1, 312_345);
        _fill(99, 100);
        _settleAt(P0);
        uint256 id = _buy(1, 0);
        uint256 bucket = g.pickOf(id);
        assertEq(bucket, 312_345);
    }

    function test_oneTicketPerWalletPerDraw() public {
        _start();
        _buy(1, 300_000);
        _fund(_wallet(1), 100 * U);
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.WalletLimit.selector);
        _tb(300_001);
    }

    function test_aFullFieldRefusesTheNextTicket() public {
        BullsSettings.Params memory p = _params();
        p.maxField = 120;
        g = _deploy(p);
        _start();
        _fill(120, 0);
        _fund(_wallet(500), 100 * U);
        vm.prank(_wallet(500));
        vm.expectRevert(BullsTF.FieldFull.selector);
        _tb(300_000);
    }

    function test_twentyPercentIsEscrowedAndTheRestIsPot() public {
        _start();
        _fill(10, 0);
        assertEq(g.treasuryEscrow(), 20 * U);
        assertEq(g.prizePot(), 80 * U);
        assertEq(g.treasuryBalance(), 0);
        _assertBooks();
    }

    function test_escrowIsReleasedOnlyWhenTheDrawResolves() public {
        _start();
        _draw(100, 0);
        assertEq(g.treasuryBalance(), 200 * U);
        assertEq(g.treasuryEscrow(), 0);
        _fill(100, 0);
        assertEq(g.treasuryBalance(), 200 * U, "the open draw's share stays escrowed");
        vm.prank(owner);
        vm.expectRevert(BullsTF.InsufficientBalance.selector);
        g.withdrawTreasury(200 * U + 1, owner);
    }

    function test_winningsMustCoverTheTicket() public {
        _start();
        _fund(_wallet(1), 0);
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.InsufficientBalance.selector);
        _tbw(300_000);
    }

    function test_aWinnerBuysTheNextTicketFromWinnings() public {
        _start();
        uint256 id = _buy(1, 300_000);           // exact: wins tier one
        _fill(99, 100);
        _settleAt(P0);
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        g.settleTickets(ids);
        (, , , , , , , , uint256 credit) = g.players(_wallet(1));
        assertGt(credit, 10 * U);
        uint256 before = usdc.balanceOf(_wallet(1));
        vm.prank(_wallet(1));
        _tbw(0);
        (, , , , , , , , uint256 after_) = g.players(_wallet(1));
        assertEq(after_, credit - 10 * U);
        assertEq(usdc.balanceOf(_wallet(1)), before, "no transfer");
        _assertBooks();
    }

    // ── Draw one, worked by hand ──────────────────────────────────────────────

    function test_drawOneSizesToFiftyPercentAndSplitsAsDocumented() public {
        _start();
        uint256 t1 = _buy(1, 300_000);
        _fill(99, 100);
        assertEq(g.prizePot(), 800 * U);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, slot);
        uint256[3] memory wantHeads = [uint256(144_000_000), 42_666_666, 14_666_666];
        uint256[3] memory wantCounts = [uint256(1), 3, 6];
        vm.expectEmit(true, true, false, true);
        emit BullsTF.DrawResolved(1, 1, wantHeads, wantCounts);
        g.settleDraw(rid);
        // 50% of $800 is $400. T1 36% = $144.00 to 1 winner, T2 32% = $128.00 over 3,
        // T3 22% = $88.00 over 6, reseed 10% = $40.00 back to the pot.
        (, , , , , uint256[3] memory ph) = g.epochInfo(1);
        assertEq(ph[0], 144_000_000);
        assertEq(ph[1], 42_666_666);
        assertEq(ph[2], 14_666_666);
        uint256 owed = 144_000_000 + 42_666_666 * 3 + 14_666_666 * 6;
        assertEq(g.prizesOwed(), owed);
        assertEq(g.prizePot(), 800 * U - owed);
        assertEq(g.lastPaidAmount(), 400 * U);
        (uint256 tier, uint256 prize) = g.tierOf(t1);
        assertEq(tier, 0);
        assertEq(prize, 144_000_000);
        _assertBooks();
    }

    function test_drawOneEmitsItsSizeAndTheOpeningRule() public {
        _start();
        _fill(100, 0);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, slot);
        vm.expectEmit(true, true, false, true);
        emit BullsTF.DrawSized(1, 1, rid, uint256(P0), 400 * U, SeasonArc.Bind.OPENING);
        g.settleDraw(rid);
    }

    // ── The closing draw ──────────────────────────────────────────────────────

    function _season(uint256 n) internal {
        _start();
        for (uint256 d = 1; d <= 30; d++) _draw(n, 0);
    }

    function test_theLastDrawPaysTheWholePotAndWithholdsNothing() public {
        _start();
        for (uint256 d = 1; d < 30; d++) _draw(100, 0);
        _fill(100, 0);
        uint256 pot = g.prizePot();
        _settleAt(P0);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        assertEq(g.lastPaidAmount(), pot, "sized to the whole pot");
        (, , , , , uint256[3] memory ph) = g.epochInfo(g.currentEpoch());
        // Shares of 9,000: T1 3,600 (40%), T2 3,200 (35.56%), T3 the rest.
        assertEq(ph[0], (pot * 3_600) / 9_000);
        assertEq(ph[1], ((pot * 3_200) / 9_000) / 3);
        assertEq(ph[2], (pot - (pot * 3_600) / 9_000 - (pot * 3_200) / 9_000) / 6);
        assertEq(g.prizePot(), 0);
        assertLt(g.beneficiaryOwed(), 10, "only rounding is left");
        _assertBooks();
    }

    function test_everyDrawPaysMoreThanTheOneBefore() public {
        _start();
        uint256 prev;
        for (uint256 d = 1; d <= 30; d++) {
            _draw(100, 0);
            uint256 paid = g.lastPaidAmount();
            assertGt(paid, prev, "every draw pays more than the one before");
            prev = paid;
        }
    }

    /// @dev Nothing is stranded: after a whole season and every claim, the contract holds
    ///      exactly the treasury, and after the treasury is withdrawn, nothing.
    function test_aWholeSeasonDrainsToZero() public {
        _season(100);
        uint256 total = g.ticketCount();
        for (uint256 from = 1; from <= total; from += 500) {
            uint256 to = from + 499 > total ? total : from + 499;
            _settleIds(from, to);
        }
        assertEq(g.prizesOwed(), 0);
        for (uint256 i; i < 100; i++) {
            (, , , , , , , , uint256 credit) = g.players(_wallet(i));
            if (credit > 0) { vm.prank(_wallet(i)); g.claimPrize(); }
        }
        assertEq(g.totalUnclaimed(), 0);
        if (g.beneficiaryOwed() > 0) g.claimResidue();
        uint256 t = g.treasuryBalance();
        assertEq(_held(), t);
        vm.prank(owner);
        g.withdrawTreasury(t, owner);
        assertEq(_held(), 0);
        _assertBooks();
    }

    // ── Draws played ──────────────────────────────────────────────────────────

    function test_aCancelledDrawIsNotADrawPlayed() public {
        _start();
        // Wallet 7 buys into a draw that is cancelled; the draw reruns and it buys again.
        _buy(7, 300_000);
        _cancelOpen();
        (, , uint32 played, uint32 tix, , , , , ) = g.players(_wallet(7));
        assertEq(played, 1, "counted at the buy, corrected at the next");
        _buy(7, 300_000);
        (, , played, tix, , , , , ) = g.players(_wallet(7));
        assertEq(played, 1);
        assertEq(tix, 1);
    }


    // ── Cancelled draws ───────────────────────────────────────────────────────

    function test_anUnderfilledDrawIsRefundedAndReopensAsTheSameDraw() public {
        _start();
        _fill(99, 0);
        uint256 t0 = g.lastPaidAmount();
        vm.warp(_slot());
        vm.expectEmit(true, true, false, true);
        emit BullsTF.DrawCancelled(1, 1, 99, 990 * U);
        g.settleDraw(0);
        (uint256 draw, BullsTF.Status st, , uint256 n, , ) = g.epochInfo(1);
        assertEq(draw, 1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
        assertEq(n, 99);
        assertEq(g.currentDraw(), 1);
        assertEq(g.currentEpoch(), 2);
        assertEq(g.refundsOwed(), 990 * U);
        assertEq(g.treasuryEscrow(), 0);
        assertEq(g.treasuryBalance(), 0, "a cancelled draw earns the treasury nothing");
        assertEq(g.prizePot(), 0);
        assertEq(g.lastPaidAmount(), t0);
        _settleIds(1, 99);
        assertEq(g.refundsOwed(), 0);
        vm.prank(_wallet(5));
        g.claimPrize();
        assertEq(usdc.balanceOf(_wallet(5)), 10 * U);
        _assertBooks();
    }


    function test_aCancelDoesNotMoveTheStallClock() public {
        _start();
        uint256 t0 = vm.getBlockTimestamp();
        _fill(50, 0);
        _cancelOpen();
        _cancelOpen();
        _cancelOpen();
        _cancelOpen();
        vm.warp(t0 + 14 days - 1);
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.closeStalledGame();
        vm.warp(t0 + 14 days);
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
    }

    // ── Claims ────────────────────────────────────────────────────────────────

    function test_settleTicketsCreditsTheOwnerWhoeverCallsItAndOnlyOnce() public {
        _start();
        uint256 id = _buy(1, 300_000);
        _fill(99, 100);
        _settleAt(P0);
        uint256[] memory ids = new uint256[](2);
        ids[0] = id;
        ids[1] = id;
        vm.prank(makeAddr("stranger"));
        g.settleTickets(ids);
        (, , , , , , , , uint256 credit) = g.players(_wallet(1));
        assertEq(credit, 144_000_000, "credited once");
        assertEq(g.totalUnclaimed(), 144_000_000);
        vm.prank(makeAddr("stranger"));
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimPrize();
    }

    function test_openTicketsAreSkipped() public {
        _start();
        uint256 id = _buy(1, 300_000);
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        g.settleTickets(ids);
        (, , bool settled, ) = g.tickets(id);
        assertFalse(settled);
        vm.expectRevert(BullsTF.DrawNotResolved.selector);
        g.tierOf(id);
    }

    function test_aLosingTicketSettlesForNothing() public {
        _start();
        uint256 id = _buy(1, 1);
        _fill(99, 100);
        _settleAt(P0);
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        vm.expectEmit(true, true, false, true);
        emit BullsTF.TicketSettled(id, _wallet(1), 0, 3);
        g.settleTickets(ids);
    }

    // ── Treasury and ownership ────────────────────────────────────────────────

    function test_theTreasuryIsTheOwnersAndGoesSomewhere() public {
        _start();
        _draw(100, 0);
        vm.expectRevert("Ownable: caller is not the owner");
        g.withdrawTreasury(1, owner);
        vm.startPrank(owner);
        vm.expectRevert(BullsTF.InvalidAddress.selector);
        g.withdrawTreasury(1, address(0));
        vm.expectRevert(BullsTF.InsufficientBalance.selector);
        g.withdrawTreasury(0, owner);
        g.withdrawTreasury(200 * U, owner);
        vm.stopPrank();
        assertEq(usdc.balanceOf(owner), 200 * U);
        _assertBooks();
    }

    function test_renounceIsDisabledAndTransferTakesTwoSteps() public {
        vm.prank(owner);
        vm.expectRevert(BullsTF.RenounceDisabled.selector);
        g.renounceOwnership();
        address next = makeAddr("next");
        vm.prank(owner);
        g.transferOwnership(next);
        assertEq(g.owner(), owner);
        vm.prank(next);
        g.acceptOwnership();
        assertEq(g.owner(), next);
    }

    // ── Sequencer ─────────────────────────────────────────────────────────────

    function test_aDownSequencerStopsSettlement() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        seq.setDown();
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        seq.setUp(vm.getBlockTimestamp() - 59 minutes);
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        seq.setReverts(true);
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        seq.setReverts(false);
        seq.setUp(vm.getBlockTimestamp() - 1 hours);
        g.settleDraw(rid);
    }

    function test_aCancelNeedsNoSequencer() public {
        _start();
        _fill(10, 0);
        seq.setDown();
        _cancelOpen();
        assertEq(g.currentEpoch(), 2);
    }

    function test_noSequencerFeedSkipsTheCheck() public {
        BullsSettings.Params memory p = _params();
        p.sequencerFeed = address(0);
        g = _deploy(p);
        seq.setDown();
        _start();
        _draw(100, 0);
        assertEq(g.currentDraw(), 2);
    }

    function test_aWrongRoundIsRefused() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot());
        uint80 first = feed.push(P0, vm.getBlockTimestamp());
        uint80 second = feed.push(P0 + 1, vm.getBlockTimestamp() + 1);
        vm.warp(vm.getBlockTimestamp() + 2);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(second);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(first - 1);
        g.settleDraw(first);
    }


    function test_creditExactlyEqualToTheTicketBuysIt() public {
        _start();
        _buy(1, 300_000);
        _cancelOpen();
        _settleIds(1, 1);
        vm.prank(_wallet(1));
        _tbw(0);
        (, , , , , , , , uint256 credit) = g.players(_wallet(1));
        assertEq(credit, 0);
        _assertBooks();
    }

    function test_theSequencerGraceIsAFullHour() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        seq.setUp(vm.getBlockTimestamp() - 1 hours + 1);
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        seq.setUp(vm.getBlockTimestamp() - 1 hours);
        g.settleDraw(rid);
    }

    /// @dev The walk starts at the ceiling, not at the price: from $10^22 it would take about
    ///      10^16 calls to arrive.
    ///      From the ceiling down to the field is about 1,500 summary ranges, so two calls.
    function test_aPriceFarAboveTheCeilingSettlesInTwoCalls() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot());
        uint80 rid = feed.push(int256(1e30), vm.getBlockTimestamp());
        g.settleDraw(rid);
        g.continueSettle();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN), "resolved by the second call");
    }

    /// @dev The demo settings: ten wallets of five tickets fill a 50-ticket draw, which runs.
    function test_theDemoSettingsRunADrawFromTenWallets() public {
        BullsSettings.Params memory p = BullsSettings.ethBaseSepoliaDemo(beneficiary);
        p.usdc = address(usdc); p.priceFeed = address(feed);
        g = _deploy(p);
        _start();
        for (uint256 w; w < 10; w++) {
            for (uint256 t; t < 5; t++) _buy(w, 299_990 + w * 5 + t);
        }
        _fund(_wallet(0), 100 * U);
        vm.prank(_wallet(0));
        vm.expectRevert(BullsTF.WalletLimit.selector);
        _tb(300_000);
        _settleAt(P0);
        (, BullsTF.Status st, , uint256 n, , uint256[3] memory ph) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        assertEq(n, 50);
        uint256[3] memory c = g.winnerCounts(50);
        assertEq(c[0], 1); assertEq(c[1], 1); assertEq(c[2], 3);
        assertEq(ph[2], 14_666_666, "tier three at 50 tickets clears $10");
        _settleIds(1, 50);
        assertEq(g.prizesOwed(), 0);
        _assertBooks();
    }

    function test_anAnswerTooLargeToStoreIsRefused() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot());
        uint80 rid = feed.push(int256(uint256(type(uint128).max) + 1), vm.getBlockTimestamp());
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(rid);
    }

    function test_whileSettlingNothingElseRuns() public {
        _start();
        for (uint256 i; i < 100; i++) _buy(i, i < 5 ? 300_000 + i : g.MAX_PREDICTION() - i);
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        g.settleDraw(rid);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.SETTLING));
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.settleDraw(rid);
        _fund(_wallet(500), 100 * U);
        vm.prank(_wallet(500));
        vm.expectRevert(BullsTF.WrongPhase.selector);
        _tb(1);
        vm.warp(vm.getBlockTimestamp() + 30 days);
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.closeStalledGame();
        _finishWalk();
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.continueSettle();
    }

    function test_aSequencerWithNoStartTimeOrOneInTheFutureStopsSettlement() public {
        _start();
        _fill(100, 0);
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        seq.setRaw(0, 0);
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        seq.setRaw(0, vm.getBlockTimestamp() + 1);
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        seq.setUp(1);
        g.settleDraw(rid);
    }

    function test_anEndedGameTakesNoTicketsAndNoSettlement() public {
        _start();
        for (uint256 d = 1; d <= 30; d++) _draw(100, 0);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _fund(_wallet(0), 100 * U);
        vm.prank(_wallet(0));
        vm.expectRevert(BullsTF.WrongPhase.selector);
        _tb(300_000);
        vm.prank(_wallet(0));
        vm.expectRevert(BullsTF.WrongPhase.selector);
        _tbw(300_000);
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.settleDraw(0);
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.continueSettle();
    }
}
