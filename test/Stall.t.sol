// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";

/// @notice The stall hatch, the per-ticket sweep and the residue.
contract StallTest is Base {
    function _fill(uint256 n, uint256 walletBase) internal {
        for (uint256 i; i < n; i++) _buy(walletBase + i, 299_950 + (i * 7) % 100);
    }

    function _claimAll(uint256 from, uint256 to) internal {
        for (uint256 i = from; i < to; i++) {
            (, , , , , , , uint256 credit) = g.players(_wallet(i));
            if (credit > 0) { vm.prank(_wallet(i)); g.claimPrize(); }
        }
    }

    function test_aHealthyGameCannotBeClosed() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        vm.warp(vm.getBlockTimestamp() + 14 days - 1);
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.closeStalledGame();
    }

    function test_closingBeforeTheStartOrAfterTheEndIsRefused() public {
        vm.warp(vm.getBlockTimestamp() + 365 days);
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.closeStalledGame();
        _start();
        for (uint256 d = 1; d <= 30; d++) {
            _fill(100, 0);
            _settleAt(P0);
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        vm.warp(vm.getBlockTimestamp() + 365 days);
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.closeStalledGame();
    }

    function test_aGameThatNeverFillsADrawCanBeClosed() public {
        uint256 t0 = vm.getBlockTimestamp();
        _start();
        _fill(40, 0);
        vm.warp(t0 + 14 days);
        g.closeStalledGame();
        assertEq(g.sweepRate(), 0);
        assertEq(g.refundsOwed(), 400 * U);
        _settleIds(1, 40);
        _claimAll(0, 40);
        assertEq(usdc.balanceOf(_wallet(3)), 10 * U);
        assertEq(_held(), 0);
        _assertBooks();
    }

    /// @dev The case the guard exists for: a full draw past its slot, its price public. Losers
    ///      may not refund themselves by closing while anyone can still settle.
    function test_aFullDrawPastItsSlotGetsItsOwnStallTimeout() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);                           // draw 1 resolved
        _fill(100, 0);
        uint256 slot = _slot();
        uint256 resolvedAt = vm.getBlockTimestamp();
        vm.warp(resolvedAt + 14 days);           // the season clock has run out ...
        assertGt(vm.getBlockTimestamp(), slot);
        vm.expectRevert(BullsTF.StillSettleable.selector);
        g.closeStalledGame();                    // ... but the draw's own has not
        vm.warp(slot + 14 days - 1);
        vm.expectRevert(BullsTF.StillSettleable.selector);
        g.closeStalledGame();
        assertEq(g.stalledEpoch(), 0, "zero until a stall close");
        vm.warp(slot + 14 days);
        uint256 open = g.currentEpoch();
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        assertEq(g.stalledEpoch(), open, "the epoch the close refunded");
    }

    /// @dev A sequencer that never comes back cannot hold the money: settlement stays refused,
    ///      and the close opens once the draw's own timeout has passed.
    function test_aSequencerThatNeverRecoversCannotLockTheGame() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _fill(100, 0);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, slot);
        seq.setDown();
        vm.expectRevert(BullsTF.SequencerNotReady.selector);
        g.settleDraw(rid);
        vm.warp(slot + 14 days);
        g.closeStalledGame();
        _settleIds(101, 200);
        assertEq(g.refundsOwed(), 0);
        _assertBooks();
    }

    function test_aDrawUnderTheMinimumPastItsSlotCanBeClosedAtTheSeasonTimeout() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        uint256 t = vm.getBlockTimestamp();
        _fill(50, 0);
        vm.warp(t + 14 days);
        g.closeStalledGame();
        assertEq(g.refundsOwed(), 500 * U);
    }

    function test_theStallRefundsTheOpenDrawAndSweepsThePotPerResolvedTicket() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _fill(120, 0);                           // wallets 0..119; 100..119 are new
        _settleAt(P0);
        _fill(100, 0);                           // draw 3, never settled
        uint256 pot = g.prizePot();
        uint256 owedRefund = 100 * 10 * U;
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        assertEq(g.prizePot(), 0);
        assertEq(g.refundsOwed(), owedRefund);
        // The pot after refunding draw 3 is shared over the 220 tickets of draws 1 and 2.
        uint256 left = pot - (owedRefund - 200 * U);
        assertEq(g.sweepRate(), left / 220);
        assertEq(g.sweepPool(), left - left % 220);
        assertEq(g.beneficiaryOwed(), left % 220);

        // A two-draw wallet takes two shares; a one-draw wallet one; the stalled ticket is
        // refunded, not swept.
        vm.prank(_wallet(0));
        g.claimSweep();
        assertEq(usdc.balanceOf(_wallet(0)), 2 * g.sweepRate());
        vm.prank(_wallet(110));
        g.claimSweep();
        assertEq(usdc.balanceOf(_wallet(110)), g.sweepRate());
        vm.prank(_wallet(0));
        vm.expectRevert(BullsTF.AlreadyClaimed.selector);
        g.claimSweep();
        vm.prank(makeAddr("outsider"));
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimSweep();
        _assertBooks();
    }

    function test_aWalletWhoseOnlyTicketStalledGetsItsMoneyBackAndNoShare() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _buy(777, 300_000);
        _fill(99, 0);
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        vm.prank(_wallet(777));
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimSweep();
        _settleIds(101, 101);
        vm.prank(_wallet(777));
        g.claimPrize();
        assertEq(usdc.balanceOf(_wallet(777)), 10 * U);
    }

    /// @dev Every claim made, the residue paid and the treasury withdrawn: nothing is left.
    function test_afterAStallEverythingDrainsToZero() public {
        _start();
        for (uint256 d; d < 3; d++) { _fill(100, 0); _settleAt(P0); }
        _fill(100, 0);
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        _settleIds(1, g.ticketCount());
        _claimAll(0, 100);
        for (uint256 i; i < 100; i++) { vm.prank(_wallet(i)); g.claimSweep(); }
        assertEq(g.sweepPool(), 0);
        if (g.beneficiaryOwed() > 0) g.claimResidue();
        vm.startPrank(owner);
        g.withdrawTreasury(g.treasuryBalance(), owner);
        vm.stopPrank();
        assertEq(_held(), 0);
        _assertBooks();
    }

    function test_theResidueTakesSurplusOnlyAfterTheEnd() public {
        _start();
        _fill(100, 0);
        usdc.mint(address(g), 5 * U);            // a stray transfer
        vm.expectRevert(BullsTF.WrongPhase.selector);
        g.claimResidue();
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        g.claimResidue();
        assertEq(usdc.balanceOf(beneficiary), 5 * U);
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimResidue();
        (uint256 held, uint256 owed, bool ok) = g.solvency();
        assertEq(held, owed);
        assertTrue(ok);
    }

    /// @dev Money taken from the contract by the token's issuer: the residue pays what there is
    ///      and keeps the rest of its debt on the books.
    function test_aResidueClaimShortOfTheDebtKeepsTheRest() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _fill(100, 0);
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        uint256 debt = g.beneficiaryOwed();
        assertGt(debt, 0);
        usdc.burn(address(g), debt / 2 + 1);
        g.claimResidue();
        assertEq(usdc.balanceOf(beneficiary), debt - debt / 2 - 1);
        assertEq(g.beneficiaryOwed(), debt / 2 + 1, "the unpaid part stays owed");
        (, , bool ok) = g.solvency();
        assertFalse(ok, "and the books say so");
    }

    /// @dev A shortfall larger than the beneficiary's whole share: the beneficiary stands last, so
    ///      the residue pays nothing and every other claim keeps what is left.
    function test_aShortfallBeyondTheBeneficiarysShareLeavesNothingToClaim() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _fill(100, 0);
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        uint256 debt = g.beneficiaryOwed();
        assertGt(debt, 0);
        usdc.burn(address(g), debt + 1);
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimResidue();
        assertEq(usdc.balanceOf(beneficiary), 0, "the beneficiary takes nothing");
        assertEq(g.beneficiaryOwed(), debt, "its debt stays on the books");
        (uint256 held, uint256 owed, bool ok) = g.solvency();
        assertFalse(ok);
        assertEq(owed - held, debt + 1, "the gap is what was taken");
    }

    /// @dev A full draw before its slot gets its own stall timeout too. Here draw one takes five
    ///      attempts to fill; with picks closed and the slot a day away, the season clock has run
    ///      out, but nobody may close the game until 14 days after that draw's slot.
    function test_aFullDrawBeforeItsSlotCannotBeClosed() public {
        uint256 t0 = vm.getBlockTimestamp();
        _start();
        for (uint256 i; i < 4; i++) {
            _buy(i, 300_000);
            _cancelOpen();
        }
        for (uint256 i; i < 100; i++) _buy(100 + i, 299_950 + i);
        uint256 slot = _slot();
        assertEq(slot, t0 + 15 days);
        vm.warp(t0 + 14 days);
        vm.prank(_wallet(150));
        vm.expectRevert(BullsTF.StillSettleable.selector);
        g.closeStalledGame();
        vm.warp(slot + 14 days - 1);
        vm.expectRevert(BullsTF.StillSettleable.selector);
        g.closeStalledGame();
        vm.warp(slot + 14 days);
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
    }

    function test_theEventsOfAStallClose() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _fill(100, 0);
        uint256 pot = g.prizePot();
        vm.warp(_slot() + 14 days);
        uint256 left = pot - 800 * U;
        vm.expectEmit(true, false, false, true);
        emit BullsTF.StalledOut(2, 1_000 * U, left - left % 100, left % 100);
        g.closeStalledGame();
        uint256[] memory ids = new uint256[](1);
        ids[0] = 101;
        vm.expectEmit(true, true, false, true);
        emit BullsTF.TicketSettled(101, _wallet(0), 10 * U, 4);
        g.settleTickets(ids);
    }

    function test_buyingStopsAWeekAfterTheLastResolvedDraw() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        uint256 t = vm.getBlockTimestamp();
        _fill(50, 0);
        _cancelOpen();                           // reopens; the clock does not move
        _cancelOpen();
        vm.warp(t + 7 days);
        _buy(900, 300_000);
        vm.warp(t + 7 days + 1);
        assertLt(vm.getBlockTimestamp(), g.picksCloseAt(), "picks are still open");
        _fund(_wallet(901), 100 * U);
        vm.prank(_wallet(901));
        vm.expectRevert(BullsTF.GameStalled.selector);
        g.buyTicket(300_000);
    }

    /// @dev KNOWN_ISSUES 16: one cancellation called more than a day late reaches the sales stop.
    ///      Draw two's cancel at slot + 25 hours pushes the rerun past the next slot, so its picks
    ///      are still open when sales stop, seven days after draw one resolved.
    function test_oneLateCancellationReachesTheSalesStop() public {
        _start();
        _fill(100, 0);
        _settleAt(P0);
        uint256 t = vm.getBlockTimestamp();
        _fill(50, 0);
        vm.warp(_slot() + 25 hours);
        g.settleDraw(0);
        vm.warp(t + 7 days + 1);
        assertLt(vm.getBlockTimestamp(), g.picksCloseAt(), "the rerun's picks are open");
        _fund(_wallet(900), 100 * U);
        vm.prank(_wallet(900));
        vm.expectRevert(BullsTF.GameStalled.selector);
        g.buyTicket(300_000);
    }

    /// @dev KNOWN_ISSUES 16. A rerun that filled before the sales stop still settles at its slot,
    ///      and sales reopen: reaching the stop does not end the game by itself.
    function test_aRerunFilledBeforeTheSalesStopStillSettlesAndSalesReopen() public {
        _start();
        for (uint256 i; i < 100; i++) _buy(i, 299_950 + i);
        _settleAt(P0);
        uint256 t0 = vm.getBlockTimestamp();
        for (uint256 i; i < 10; i++) _buy(i, 299_950 + i);
        vm.warp(_slot() + 1 days + 1);
        g.settleDraw(0);                                    // cancelled more than a day late
        assertEq(_slot(), t0 + 9 days, "the rerun's slot is nine days after draw one");
        for (uint256 i; i < 100; i++) _buy(i, 299_950 + i);

        vm.warp(t0 + 7 days + 1);
        address late = _wallet(500);
        _fund(late, 100e6);
        vm.prank(late);
        vm.expectRevert(BullsTF.GameStalled.selector);
        g.buyTicket(300_000);

        _settleAt(P0);
        assertEq(g.currentDraw(), 3, "the rerun resolved after the sales stop");
        vm.prank(late);
        g.buyTicket(300_000);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN));
        _assertBooks();
    }

    function test_beforeTheFirstDrawBuyingNeverHalts() public {
        _start();
        _fill(10, 0);
        for (uint256 i; i < 3; i++) _cancelOpen();
        _buy(500, 300_000);
    }

    /// @dev A one-unit ticket leaves a pot smaller, in USDC units, than the resolved tickets it
    ///      would be shared over: the share per ticket is zero, the whole pot goes to the
    ///      beneficiary, and a sweep claim has nothing to pay.
    function test_aPotSmallerThanTheResolvedTicketsGoesWholeToTheBeneficiary() public {
        BullsSettings.Params memory p = _params();
        p.ticketPrice = 1;
        g = _deploy(p);
        _start();
        _fill(100, 0);
        _settleAt(P0);
        _fill(100, 0);
        uint256 left = g.prizePot() - 100;
        assertGt(left, 0);
        assertLt(left, 100);
        vm.warp(_slot() + 14 days);
        g.closeStalledGame();
        assertEq(g.sweepRate(), 0);
        assertEq(g.sweepPool(), 0);
        assertEq(g.beneficiaryOwed(), left);
        vm.prank(_wallet(0));
        vm.expectRevert(BullsTF.NothingToClaim.selector);
        g.claimSweep();
        _assertBooks();
    }
}
