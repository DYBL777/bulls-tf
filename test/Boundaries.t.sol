// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";

/**
 * @notice Ranking at the edges of the bitmaps (multiples of 256 and 65,536 buckets), at the
 *         floor and the ceiling, with the price on an exact half step, and in walks that span
 *         calls; the first-slot stall rule; and the two feed-upgrade cases KNOWN_ISSUES 6
 *         describes, shown rather than described.
 */
contract BoundariesTest is Base {
    struct T { uint256 id; uint256 bucket; uint256 pos; uint256 dist; }

    function _r(uint256 seed, uint256 i) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode(seed, i)));
    }

    function _less(T memory a, T memory b) internal pure returns (bool) {
        if (a.dist != b.dist) return a.dist < b.dist;
        if (a.bucket != b.bucket) return a.bucket < b.bucket;
        return a.pos < b.pos;
    }

    function _fixPos(T[] memory ts) internal pure {
        for (uint256 i; i < ts.length; i++) {
            uint256 pos = 1;
            for (uint256 j; j < i; j++) if (ts[j].bucket == ts[i].bucket) pos++;
            ts[i].pos = pos;
        }
    }

    function _check(T[] memory ts, uint256 price) internal view {
        uint256 n = ts.length;
        for (uint256 i; i < n; i++) {
            uint256 v = ts[i].bucket * STEP;
            ts[i].dist = v > price ? v - price : price - v;
        }
        uint256[3] memory c = g.winnerCounts(n);
        uint256[3] memory k = [c[0], c[0] + c[1], c[0] + c[1] + c[2]];
        uint256[4] memory seen;
        for (uint256 i; i < n; i++) {
            uint256 rank = 1;
            for (uint256 j; j < n; j++) if (j != i && _less(ts[j], ts[i])) rank++;
            uint256 want = rank <= k[0] ? 0 : rank <= k[1] ? 1 : rank <= k[2] ? 2 : 3;
            (uint256 tier,) = g.tierOf(ts[i].id);
            assertEq(tier, want, "tier differs from the reference");
            seen[tier]++;
        }
        assertEq(seen[0], c[0]);
        assertEq(seen[1], c[1]);
        assertEq(seen[2], c[2]);
    }

    function _settleFull(uint256 price) internal returns (uint256 calls) {
        uint256 slot = _slot();
        if (vm.getBlockTimestamp() < slot) vm.warp(slot);
        uint80 rid = feed.push(int256(price), vm.getBlockTimestamp());
        g.settleDraw(rid);
        calls = 1 + _finishWalk();
    }

    // ── Ranking at word and summary-word boundaries, multi-call walks ─────────

    /// forge-config: default.fuzz.runs = 24
    /// forge-config: test.fuzz.runs = 24
    function testFuzz_rankingAcrossWordAndSummaryEdges(uint256 seed) public {
        seed = bound(seed, 1, 1e12);
        _start();
        uint256 n = 120;
        T[] memory ts = new T[](n);
        uint256[4] memory anchors;
        for (uint256 j; j < 4; j++) anchors[j] = (1 + _r(seed, 900 + j) % 1500) << 16;
        for (uint256 i; i < n; i++) {
            uint256 r = _r(seed, i);
            uint256 pred;
            uint256 kind = r % 10;
            if (kind == 0) pred = g.MAX_PREDICTION() - (r >> 8) % 3;      // parked at the ceiling
            else if (kind == 1) pred = 1 + (r >> 8) % 3;                   // parked at the floor
            else pred = anchors[(r >> 8) % 4] + ((r >> 16) % 601) - 300;   // word/summary edges
            ts[i].id = _buy(seed * 1_000 + i, pred);
            ts[i].bucket = pred;
        }
        _fixPos(ts);
        uint256 a = anchors[_r(seed, 77) % 4];
        uint256 fr = _r(seed, 78) % 3;
        uint256 frac = fr == 0 ? 0 : fr == 1 ? STEP / 2 : _r(seed, 79) % STEP;
        uint256 price = (a + (_r(seed, 80) % 801) - 400) * STEP + frac;
        uint256 calls = _settleFull(price);
        emit log_named_uint("calls", calls);
        _check(ts, price);
    }

    /// @dev Two far groups straddling summary-word boundaries, price at their exact midpoint so
    ///      cross-group ties are common, and enough empty range that the walk exhausts its
    ///      budget mid-walk and resumes.
    /// forge-config: default.fuzz.runs = 16
    /// forge-config: test.fuzz.runs = 16
    function testFuzz_aMultiCallWalkWithMidpointTies(uint256 seed) public {
        seed = bound(seed, 1, 1e12);
        _start();
        uint256 A = 48 << 16;
        uint256 B = 1_500 << 16;
        T[] memory ts = new T[](120);
        for (uint256 i; i < 120; i++) {
            uint256 r = _r(seed, i);
            uint256 pred;
            if (i % 24 == 0) pred = g.MAX_PREDICTION() - (r % 3);
            else if (i % 24 == 1) pred = 1 + (r % 3);
            else pred = (i % 2 == 0 ? A : B) + ((r >> 8) % 41) - 20;
            ts[i].id = _buy(seed * 1_000 + i, pred);
            ts[i].bucket = pred;
        }
        _fixPos(ts);
        uint256 price = (A + B) * STEP / 2;
        uint256 calls = _settleFull(price);
        assertGt(calls, 1, "walk did not span calls");
        _check(ts, price);
    }

    /// @dev Exact buckets at 255/256/257, 65,535/65,536/65,537, 131,071/131,072 and the floor,
    ///      with the price on the exact tie between 65,535 and 65,536.
    function test_exactTiesAtWordAndSummaryEdges() public {
        _start();
        uint256[10] memory preds = [uint256(255), 256, 257, 65_535, 65_536, 65_537, 131_071, 131_072, 1, 2];
        T[] memory ts = new T[](120);
        for (uint256 i; i < 120; i++) {
            uint256 p = preds[i % 10];
            ts[i].id = _buy(i, p);
            ts[i].bucket = p;
        }
        _fixPos(ts);
        uint256 price = 65_536 * STEP - STEP / 2;   // exact tie between 65,535 and 65,536
        _settleFull(price);
        _check(ts, price);
    }

    function test_aPriceBelowOneStep() public {
        _start();
        T[] memory ts = new T[](110);
        for (uint256 i; i < 110; i++) {
            uint256 p = 1 + (i * 37) % 600;
            ts[i].id = _buy(i, p);
            ts[i].bucket = p;
        }
        _fixPos(ts);
        uint256 price = STEP / 2;                   // tie between bucket 0 (empty) and 1
        _settleFull(price);
        _check(ts, price);
    }

    // ── Stall close before the first slot ─────────────────────────────────────

    /// @dev A first slot far off does not let anyone close the game before draw one: the stall
    ///      clock starts one interval before the first slot.
    function test_aDistantFirstSlotCannotBeClosedBeforeDrawOne() public {
        uint256 t0 = vm.getBlockTimestamp();
        uint256 first = t0 + 20 days;
        vm.prank(owner);
        g.startGame(first);
        for (uint256 i; i < 500; i++) _buy(i, 300_000 + i);
        vm.warp(t0 + 14 days);
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.closeStalledGame();
        // Draw one runs on time.
        _settleFull(3_000e8);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
    }

    /// @dev If draw one never fills, the game may be closed one stall timeout after the
    ///      interval before the first slot, as after any completed draw.
    function test_aDistantFirstSlotThatNeverFillsCanBeClosed() public {
        uint256 t0 = vm.getBlockTimestamp();
        uint256 first = t0 + 20 days;
        vm.prank(owner);
        g.startGame(first);
        for (uint256 i; i < 10; i++) _buy(i, 300_000 + i);
        vm.warp(first - 3 days + 14 days - 1);
        if (vm.getBlockTimestamp() >= _slot()) g.settleDraw(0);      // draw one cancelled: too few
        vm.expectRevert(BullsTF.TooEarly.selector);
        g.closeStalledGame();
        vm.warp(first - 3 days + 14 days);
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
    }

    // ── Feed phase changes ────────────────────────────────────────────────────

    function _fill100() internal {
        for (uint256 i; i < 100; i++) _buy(i, 299_950 + (i * 7) % 100);
    }

    /// @dev The old aggregator still publishing after the proxy switched, both phases with a
    ///      provably first round after the slot. Once the new phase has published, the old
    ///      phase's later rounds do not count: the settler has one round, not two.
    function test_anOldAggregatorStillPublishingIsNotRead() public {
        _start();
        _fill100();
        uint256 slot = _slot();
        feed.push(3_000e8, slot - 300);                     // phase 1, before the slot
        feed.push(3_000e8, slot - 100);                     // phase 1, last before the slot
        uint80 oldFirst = feed.push(3_050e8, slot + 2 hours); // phase 1, first after the slot
        feed.newPhase();
        feed.push(2_990e8, slot - 250);  // phase 2 began before the slot, in parallel
        uint80 newFirst = feed.push(2_950e8, slot + 3 hours); // phase 2, first after the slot
        vm.warp(slot + 4 hours);

        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(oldFirst);
        g.settleDraw(newFirst);
        _finishWalk();
        (, , , , uint256 price, ) = g.epochInfo(1);
        assertEq(price, 2_950e8);
    }

    /// @dev The case an audit raised: the feed switched aggregators before the season began and
    ///      the retired one kept publishing either side of every slot. Over eight draws only the
    ///      current aggregator's round settles.
    function test_anAggregatorRetiredBeforeTheSeasonIsNeverRead() public {
        feed.newPhase();
        feed.push(P0, vm.getBlockTimestamp());
        _start();
        uint64 oldAgg = 1;
        for (uint256 d = 1; d <= 8; d++) {
            _fill100();
            uint256 slot = _slot();
            uint80 oldBefore = feed.idFor(1, ++oldAgg);
            feed.setRaw(oldBefore, 3_000_10000000, slot - 60, oldBefore);
            uint80 oldFirst = feed.idFor(1, ++oldAgg);
            feed.setRaw(oldFirst, 3_000_37000000, slot + 20, oldFirst);
            feed.push(3_000_02000000, slot - 30);
            uint80 newFirst = feed.push(2_999_94000000, slot + 45);
            vm.warp(slot + 60);
            uint256 epoch = g.currentEpoch();
            vm.expectRevert(BullsTF.BadRound.selector);
            g.settleDraw(oldFirst);
            g.settleDraw(newFirst);
            _finishWalk();
            (, , , , uint256 price, ) = g.epochInfo(epoch);
            assertEq(price, 2_999_94000000);
        }
        assertEq(g.currentDraw(), 9);
        _assertBooks();
    }

    /// @dev A switch after the slot: the old aggregator's first round after the slot came before
    ///      the new phase began, so it settles, and the new phase's first round (unprovable, more
    ///      than an hour on) does not.
    function test_aSwitchAfterTheSlotSettlesOnTheOldAggregatorsRound() public {
        _start();
        _fill100();
        uint256 slot = _slot();
        feed.push(3_000e8, slot - 100);
        uint80 oldFirst = feed.push(3_010e8, slot + 30);
        feed.newPhase();
        uint80 newOne = feed.push(3_020e8, slot + 2 hours);
        vm.warp(slot + 3 hours);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(newOne);
        g.settleDraw(oldFirst);
        _finishWalk();
        (, , , , uint256 price, ) = g.epochInfo(1);
        assertEq(price, 3_010e8);
    }

    /// @dev KNOWN_ISSUES 6, the ordinary upgrade. The new aggregator runs beside the old one before
    ///      the proxy switches, so its first round predates the slot. Settled before the switch,
    ///      the draw takes the old aggregator's round; settled after it, that round was published
    ///      after the new phase began and is refused, and the new aggregator's round settles. At
    ///      any moment one round is acceptable, but which one depends on when the draw is settled.
    function test_knownIssue6_anUpgradeBetweenTheSlotAndItsSettlementChangesThePrice() public {
        _start();
        _fill100();
        uint256 slot = _slot();
        feed.push(3_000e8, slot - 100);
        uint80 oldFirst = feed.push(300_037_000_000, slot + 60);
        uint80 newFirst = feed.idFor(2, 2);
        vm.warp(slot + 5 minutes);

        uint256 snap = vm.snapshotState();
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(newFirst);                       // the proxy has no phase 2 yet
        g.settleDraw(oldFirst);
        _finishWalk();
        (, , , , uint256 before, ) = g.epochInfo(1);
        vm.revertToState(snap);

        // The switch: phase 2's rounds were published by the new aggregator before it.
        feed.newPhase();
        feed.setRaw(feed.idFor(2, 1), 2_999e8, slot - 1 hours, feed.idFor(2, 1));
        feed.setRaw(newFirst, 299_994_000_000, slot + 90, newFirst);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(oldFirst);
        g.settleDraw(newFirst);
        _finishWalk();
        (, , , , uint256 afterSwitch, ) = g.epochInfo(1);

        assertEq(before, 300_037_000_000, "settled before the switch: $3,000.37");
        assertEq(afterSwitch, 299_994_000_000, "settled after it: $2,999.94");
    }

    /// @dev KNOWN_ISSUES 6, what is left. A new aggregator whose first round lands within an hour
    ///      after the slot, with the old one publishing in between: the old round is first and
    ///      published before the new phase began, and the new phase's first round cannot be
    ///      proven not first, so it counts inside the hour. The settler chooses.
    function test_knownIssue6_aSwitchWithinAnHourOfASlotCanOfferTwoRounds() public {
        _start();
        _fill100();
        uint256 slot = _slot();
        feed.push(3_000e8, slot - 100);
        uint80 oldFirst = feed.push(3_050e8, slot + 10 minutes);
        feed.newPhase();
        uint80 newFirst = feed.push(2_950e8, slot + 30 minutes);
        vm.warp(slot + 2 hours);

        uint256 snap = vm.snapshotState();
        g.settleDraw(oldFirst);
        _finishWalk();
        (, , , , uint256 p1, ) = g.epochInfo(1);
        vm.revertToState(snap);
        g.settleDraw(newFirst);
        _finishWalk();
        (, , , , uint256 p2, ) = g.epochInfo(1);
        assertEq(p1, 3_050e8);
        assertEq(p2, 2_950e8);
    }

    /// @dev KNOWN_ISSUES 6. The old aggregator stops before the slot; the new phase's first
    ///      round lands more than an hour after the slot. No round is acceptable even though the
    ///      feed is live again; the full draw can only be stall-closed, which ends the season.
    function test_knownIssue6_aFeedUpgradeCanLeaveADrawUnsettleable() public {
        _start();
        _fillAndResolveDrawOne();
        _fill100();
        uint256 slot = _slot();
        feed.push(3_000e8, slot - 100);
        feed.newPhase();
        uint80 r1 = feed.push(3_000e8, slot + 61 minutes);
        uint80 r2 = feed.push(3_001e8, slot + 90 minutes);
        uint80 r3 = feed.push(3_002e8, slot + 120 minutes);
        vm.warp(slot + 3 hours);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(r1);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(r2);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(r3);
        vm.warp(slot + 14 days);
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        assertEq(g.currentDraw(), 2, "a 30-draw season ended at draw 2");
    }

    /// @dev KNOWN_ISSUES 6, a case the overlap rule adds. The old aggregator is silent across the
    ///      slot for over an hour, the new one starts more than an hour after the slot, and the old
    ///      one's first round after the slot comes after that. The old round is superseded and the
    ///      new phase's first round is outside the hour, so no round settles; before the rule, the
    ///      old round would have.
    function test_knownIssue6_aQuietFeedAcrossASwitchCanLeaveADrawUnsettleable() public {
        _start();
        _fill100();
        uint256 slot = _slot();
        uint80 oldFirst = feed.push(3_000e8, slot - 100) + 1; // the old aggregator's next round
        feed.newPhase();
        uint80 new1 = feed.push(3_000e8, slot + 61 minutes);
        feed.setRaw(oldFirst, 3_000e8, slot + 70 minutes, oldFirst);
        vm.warp(slot + 3 hours);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(oldFirst);
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(new1);
    }

    function _fillAndResolveDrawOne() internal {
        _fill100();
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, slot);
        g.settleDraw(rid);
        _finishWalk();
    }
}
