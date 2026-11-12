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

    /// @dev KNOWN_ISSUES 6. The old aggregator still publishing after the proxy switched: the
    ///      old phase's first round after the slot and the new phase's first round after the
    ///      slot are both provably "first", neither within an hour of the slot. The settler
    ///      chooses.
    function test_knownIssue6_aFeedUpgradeCanOfferTwoRounds() public {
        _start();
        _fill100();
        uint256 slot = _slot();
        feed.push(3_000e8, slot - 300);                     // phase 1, before the slot
        feed.push(3_000e8, slot - 100);                     // phase 1, last before the slot
        // phase 1, first after the slot
        uint80 oldFirst = feed.push(3_050e8, slot + 2 hours);
        feed.newPhase();
        feed.push(2_990e8, slot - 250);  // phase 2, before the slot (new aggregator, in parallel)
        // phase 2, first after the slot
        uint80 newFirst = feed.push(2_950e8, slot + 3 hours);
        vm.warp(slot + 4 hours);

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

    function _fillAndResolveDrawOne() internal {
        _fill100();
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, slot);
        g.settleDraw(rid);
        _finishWalk();
    }
}
