// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";

/// @notice Changing a pick: once per ticket, by its owner, in the open draw before picks close.
///         The ticket keeps what it paid and moves to the back of the tie order at its new
///         prediction; the positions it leaves stay counted correctly.
contract PickChangeTest is Base {
    uint256 internal constant PX = 300_000;         // $3,000 in cents

    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.totalDraws = 24;
        p.minField = 34;
        p.maxPerWallet = 20;
        p.e.lateMultBps = 10_000;
        p.l = BullsTF.FreeRules({ freeMax: 1, freeFrom: 11, freeStep: 0 });
    }

    function setUp() public override {
        super.setUp();
        _start();
    }

    /// @dev 33 wallets far from the price, so the tickets under test decide the top places.
    function _farCrowd() internal {
        for (uint256 i = 1; i <= 33; i++) _buy(100 + i, PX + 2_000 + i);
    }

    function _change(uint256 i, uint256 id, uint256 pred) internal {
        vm.prank(_wallet(i));
        g.changePick(id, pred);
    }

    function test_changedTicketGoesToTheBackOfTheTieOrder() public {
        uint256 a = _buy(1, PX);
        uint256 b = _buy(2, PX);
        _farCrowd();
        _change(1, a, PX);                           // same prediction: A now ranks after B
        _settleAt(int256(PX) * 1e6);                 // 35 tickets: 1 top winner, then 1 middle
        (uint256 tb,) = g.tierOf(b);
        (uint256 ta,) = g.tierOf(a);
        assertEq(tb, 0, "B, now first at the price, takes the top tier");
        assertEq(ta, 1, "A, moved behind B, takes the middle tier");
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    function test_aTicketLeavingTheMiddleOfABucketDoesNotCostTheOnesBehindIt() public {
        uint256 x1 = _buy(1, PX);
        uint256 x2 = _buy(2, PX);
        uint256 x3 = _buy(3, PX);
        _farCrowd();
        _change(1, x1, PX + 500);                    // X1 leaves the bucket from the front
        _settleAt(int256(PX) * 1e6);                 // 36 tickets: top 1, middle 1, bottom 2
        (uint256 t2,) = g.tierOf(x2);
        (uint256 t3,) = g.tierOf(x3);
        (uint256 t1,) = g.tierOf(x1);
        assertEq(t2, 0, "X2 is first at the price");
        assertEq(t3, 1, "X3 is second, not pushed down by the empty place X1 left");
        assertEq(t1, 2, "X1, $5 away, is third");
        _assertPrizesMatchTiers();
    }

    function test_onlyOnceOnlyTheOwnerOnlyBeforeClose() public {
        uint256 a = _buy(1, PX);
        vm.prank(_wallet(2));
        vm.expectRevert(BullsTF.PickNotChangeable.selector);
        g.changePick(a, PX + 1);
        _change(1, a, PX + 1);
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.PickNotChangeable.selector);
        g.changePick(a, PX + 2);                     // once only
        uint256 b = _buy(2, PX);
        vm.warp(_slot() - g.PICK_CUTOFF());
        vm.prank(_wallet(2));
        vm.expectRevert(BullsTF.PicksClosed.selector);
        g.changePick(b, PX + 3);
        vm.warp(_slot() - g.PICK_CUTOFF() - 1);
        vm.prank(_wallet(2));
        vm.expectRevert(BullsTF.BadPrediction.selector);
        g.changePick(b, 0);
    }

    function test_aLastDrawTicketCannotBeChanged() public {
        uint256 a = _buy(1, PX);
        _farCrowd();
        _settleAt(int256(PX) * 1e6);
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.PickNotChangeable.selector);
        g.changePick(a, PX + 1);
    }

    function test_changesDoNotMoveMoneyAndTheBooksBalanceAllSeason() public {
        uint256 changed;
        for (uint256 d = 1; d <= 24; d++) {
            uint256 first = g.ticketCount() + 1;
            for (uint256 i = 1; i <= 40; i++) _buy(i, PX - 20 + i);
            uint256 pot = g.prizePot();
            // Every third wallet moves its pick; some onto a price others already hold.
            for (uint256 i = 3; i <= 40; i += 3) { _change(i, first + i - 1, PX - 20 + (i * 7) % 40); changed++; }
            assertEq(g.prizePot(), pot, "a change moves no money");
            _settleAt(int256(PX + d) * 1e6);
            _assertPrizesMatchTiers();
            _assertBooks();
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _settleIds(1, g.ticketCount());
        _assertBooks();
        assertGt(changed, 0);
    }

    /// @dev The prizes the game owes for the last resolved draw equal the prizes its tickets'
    ///      tiers carry, so a changed pick creates or loses no prize.
    function _assertPrizesMatchTiers() internal view {
        uint256 sum;
        for (uint256 id = 1; id <= g.ticketCount(); id++) {
            (, , , bool settled, , ) = g.tickets(id);
            if (settled) continue;
            (, uint32 ep, , , , ) = g.tickets(id);
            (, BullsTF.Status st, , , , ) = g.epochInfo(ep);
            if (st != BullsTF.Status.RESOLVED) continue;
            (, uint256 prize) = g.tierOf(id);
            sum += prize;
        }
        assertEq(g.prizesOwed(), sum, "prizes owed match the tickets' tiers");
    }

    /// @dev Ranking within a bucket reads every position vacated in it, so crediting a ticket in
    ///      a tier-line bucket costs more the more picks left that bucket. MAX_DEPARTURES caps
    ///      that at 1,000. Here 2,000 tickets share one price and 1,000 of them move away: the
    ///      1,001st is refused, and crediting the last ticket still at that price, with all three
    ///      tier lines in its bucket, reads all 1,000 vacated positions (KNOWN_ISSUES 26).
    function test_creditingPastTheMostChangedPicksAllowed() public {
        uint256 first = g.ticketCount() + 1;
        for (uint256 w; w < 100; w++) {
            for (uint256 k; k < 20; k++) _buy(w, PX);
        }
        for (uint256 id = first; id < first + 1_000; id++) {
            (address o, , , , , ) = g.tickets(id);
            vm.prank(o);
            g.changePick(id, PX + 10_000 + id);
        }
        assertEq(g.MAX_DEPARTURES(), 1_000);
        (address o1001, , , , , ) = g.tickets(first + 1_000);
        vm.prank(o1001);
        vm.expectRevert(BullsTF.DeparturesFull.selector);
        g.changePick(first + 1_000, PX + 99_999);
        _settleAt(int256(PX) * 1e6);
        uint256[] memory ids = new uint256[](1);
        ids[0] = first + 1_999;
        uint256 before = gasleft();
        g.settleTickets(ids);
        uint256 used = before - gasleft();
        emit log_named_uint("gas to credit a ticket past 1,000 vacated positions", used);
        // About 1.6 million under the shipped compiler settings, 3.4 million with the optimizer
        // off (the test profile); either is far under a block's limit.
        assertLt(used, 5_000_000, "crediting past 1,000 vacated positions");
        (uint256 tier,) = g.tierOf(first + 1_999);
        assertEq(tier, 3, "the last of 1,000 at the price is outside the winners");
    }
}
