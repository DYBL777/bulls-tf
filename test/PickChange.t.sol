// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Vm} from "forge-std/Vm.sol";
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

    function test_aSettledDrawsTicketCannotBeChanged() public {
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

    /// @dev A tier line is turned into a position once, when the walk places it, so crediting
    ///      a ticket in a bucket many picks have left costs a comparison, not a pass over the
    ///      vacated positions. Here 2,000 tickets share one price and 1,000 of them move away
    ///      (the most allowed): the 1,001st is refused, and crediting the last ticket still at
    ///      that price, with all three tier lines in its bucket, stays cheap.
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
        assertLt(used, 150_000, "crediting past 1,000 vacated positions");
        (uint256 tier,) = g.tierOf(first + 1_999);
        assertEq(tier, 3, "the last of 1,000 at the price is outside the winners");
    }

    /// @dev The walk turns each tier line in a bucket into a position by a search over the
    ///      positions vacated there, once per draw. With all three lines in a bucket 1,000 picks
    ///      left, no settlement call goes near a transaction's limit. Storage is cooled before each
    ///      call so it is measured as its own transaction would be.
    function test_settlingPastTheMostChangedPicksAllowed() public {
        uint256 first = g.ticketCount() + 1;
        for (uint256 w; w < 100; w++) {
            for (uint256 k; k < 20; k++) _buy(w, PX);
        }
        for (uint256 id = first; id < first + 1_000; id++) {
            (address o, , , , , ) = g.tickets(id);
            vm.prank(o);
            g.changePick(id, PX + 10_000 + id);
        }
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, slot);
        vm.cool(address(g));
        uint256 before = gasleft();
        g.settleDraw(rid);
        uint256 worst = before - gasleft();
        while (g.phase() == BullsTF.Phase.SETTLING) {
            vm.cool(address(g));
            before = gasleft();
            g.continueSettle();
            uint256 used = before - gasleft();
            if (used > worst) worst = used;
        }
        emit log_named_uint("heaviest settlement call, three tier lines among 1,000 vacated", worst);
        assertLt(worst, 8_000_000, "settling past 1,000 vacated positions");
    }

    /// @dev The worst moment to meet a bucket picks have left: late in a call that has spent
    ///      most of its budget scanning empty range. ETH at $750,000, the field at $344,987.52,
    ///      about 1,000 scan steps away counting both sides; 1,000 of its picks moved to the floor,
    ///      further still. The searches are left to the next call, so no call goes near the
    ///      heaviest scan-only call (GAS.md).
    function test_aBucketPicksLeftIsLeftToAFreshCallWhenTheBudgetIsLow() public {
        uint256 at = 34_498_752;
        uint256 first = g.ticketCount() + 1;
        for (uint256 w; w < 100; w++) {
            for (uint256 k; k < 20; k++) _buy(w, at);
        }
        for (uint256 id = first; id < first + 1_000; id++) {
            (address o, , , , , ) = g.tickets(id);
            vm.prank(o);
            g.changePick(id, 1 + (id % 50));
        }
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(75_000_000) * 1e6, slot);
        vm.cool(address(g));
        uint256 before = gasleft();
        g.settleDraw(rid);
        uint256 worst = before - gasleft();
        uint256 calls = 1;
        while (g.phase() == BullsTF.Phase.SETTLING) {
            vm.cool(address(g));
            before = gasleft();
            g.continueSettle();
            uint256 used = before - gasleft();
            if (used > worst) worst = used;
            calls++;
        }
        emit log_named_uint("settlement calls", calls);
        emit log_named_uint("heaviest settlement call", worst);
        if (_shipping()) assertLt(worst, 7_000_000, "no call carries both a long scan and the searches");
        (uint256 tier, ) = g.tierOf(first + 1_000);
        assertEq(tier, 0, "the first ticket left at the price is in tier one");
    }

    /// @dev A search is charged to the call that runs it. 1,020 tickets at the price, 1,000 of
    ///      them moved about 1,100 scan steps above it: the first tier line is placed among the
    ///      1,000 vacated positions (166 units), which leaves the call too little to reach the
    ///      other two lines, so they go to a second call. Left uncharged, the one call would
    ///      carry the search and the whole scan.
    function test_aSearchIsChargedToTheCallThatRunsIt() public {
        uint256 first = g.ticketCount() + 1;
        for (uint256 w; w < 51; w++) {
            for (uint256 k; k < 20; k++) _buy(w, PX);
        }
        uint256 far = PX + 1_100 * 65_536;
        for (uint256 id = first; id < first + 1_000; id++) {
            (address o, , , , , ) = g.tickets(id);
            vm.prank(o);
            g.changePick(id, far + (id % 50));
        }
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(PX) * 1e6, slot);
        vm.recordLogs();
        g.settleDraw(rid);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 sig = keccak256("WalkProgress(uint256,uint256,uint256)");
        uint256 next = 99;
        for (uint256 i; i < logs.length; i++) {
            if (logs[i].topics[0] == sig) (, next) = abi.decode(logs[i].data, (uint256, uint256));
        }
        assertEq(next, 1, "the first call stops after the line it searched for");
        g.continueSettle();
        assertTrue(g.phase() != BullsTF.Phase.SETTLING, "the second call finishes the walk");
        (uint256 tier, ) = g.tierOf(first + 1_000);
        assertEq(tier, 0, "the first ticket left at the price is in tier one");
    }

    /// @dev Tickets on one price, a pseudo-random third of them moved away (some to the same
    ///      price, to its back), the rest of the field elsewhere: every ticket's tier must match
    ///      a reference that ranks the live tickets at the price by order of arrival.
    function testFuzz_tiersAmongVacatedPositionsMatchAReference(uint256 seed) public {
        uint256 n = 120;
        uint256[] memory ids = new uint256[](n);
        for (uint256 i; i < n; i++) ids[i] = _buy(i, PX);
        for (uint256 i = 1; i <= 33; i++) _buy(500 + i, PX + 2_000 + i);
        // Move about a third; a few to the same price, which sends them to the back.
        uint256[] memory order = new uint256[](2 * n); // arrival order at PX after the moves
        uint256 live;
        bool[] memory moved = new bool[](n);
        for (uint256 i; i < n; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i))) % 9;
            if (r < 2) { _change(i, ids[i], PX + 5_000 + i); moved[i] = true; }
        }
        for (uint256 i; i < n; i++) if (!moved[i]) order[live++] = ids[i];
        for (uint256 i; i < n; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i))) % 9;
            if (r == 2) { _change(i, ids[i], PX); order[live++] = ids[i]; }
        }
        // Remove from the front part the same-price movers, which were counted twice above.
        uint256[] memory seq = new uint256[](live);
        uint256 m;
        for (uint256 j; j < live; j++) {
            uint256 id = order[j];
            bool again;
            for (uint256 q = j + 1; q < live; q++) if (order[q] == id) again = true;
            if (!again) seq[m++] = id;
        }
        _settleAt(int256(PX) * 1e6);
        (, , , uint256 sold, , ) = g.epochInfo(g.currentEpoch() - 1);
        uint256[3] memory c = g.winnerCounts(sold);
        uint256[3] memory k = [c[0], c[0] + c[1], c[0] + c[1] + c[2]];
        for (uint256 j; j < m; j++) {
            uint256 want = j < k[0] ? 0 : j < k[1] ? 1 : j < k[2] ? 2 : 3;
            (uint256 got, ) = g.tierOf(seq[j]);
            assertEq(got, want, "tier of a live ticket at the price");
        }
    }

    /// @dev A buy that passes zero repeats the wallet's last prediction; after a change, that is
    ///      the prediction it changed to.
    function test_aRepeatBuyAfterAChangeUsesTheNewPrediction() public {
        uint256 id = _buy(1, PX);
        _change(1, id, PX + 777);
        uint256 again = _buy(1, 0);
        (, , , , uint64 bucket, ) = g.tickets(again);
        assertEq(bucket, PX + 777, "the repeat follows the change");
    }
}
