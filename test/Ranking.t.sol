// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";

/**
 * @notice The walk against a brute-force reference. The reference ranks every ticket by
 *         (distance, bucket, position in bucket), the documented order, by comparing it with
 *         every other ticket. The contract never sorts; it walks buckets outward and places
 *         three boundaries. Every ticket's tier must agree.
 *
 *         Also a differential check against BullsEthCRE's matching rule, which puts a ticket in
 *         a tier when its distance is at or inside that tier's cutoff distance.
 */
contract RankingTest is Base {
    struct T { uint256 id; uint256 bucket; uint256 pos; uint256 dist; }

    function _rand(uint256 seed, uint256 i) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode(seed, i)));
    }

    /// @dev Seats `n` tickets whose predictions cluster within `spread` cents of `center`, so
    ///      same-bucket ties and equal-distance pairs either side of the price are common.
    function _seat(uint256 seed, uint256 n, uint256 center, uint256 spread) internal returns (T[] memory ts) {
        ts = new T[](n);
        uint256 first = g.ticketCount() + 1;
        for (uint256 i; i < n; i++) {
            uint256 r = _rand(seed, i);
            uint256 off = r % (2 * spread + 1);
            uint256 pred = center + off - spread;
            if (pred == 0) pred = 1;
            _buy(seed * 1_000_000 + i, pred);
            ts[i].id = first + i;
            ts[i].bucket = pred;
        }
        for (uint256 i; i < n; i++) {
            uint256 pos = 1;
            for (uint256 j; j < i; j++) if (ts[j].bucket == ts[i].bucket) pos++;
            ts[i].pos = pos;
        }
    }

    function _less(T memory a, T memory b) internal pure returns (bool) {
        if (a.dist != b.dist) return a.dist < b.dist;
        if (a.bucket != b.bucket) return a.bucket < b.bucket;
        return a.pos < b.pos;
    }

    function _check(T[] memory ts, uint256 price) internal view {
        uint256 n = ts.length;
        for (uint256 i; i < n; i++) {
            uint256 v = ts[i].bucket * g.PRICE_STEP();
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

    function _settleAll(T[] memory ts) internal {
        uint256[] memory ids = new uint256[](ts.length);
        for (uint256 i; i < ts.length; i++) ids[i] = ts[i].id;
        g.settleTickets(ids);
    }

    /// forge-config: default.fuzz.runs = 48
    /// forge-config: test.fuzz.runs = 48
    function testFuzz_theWalkAgreesWithTheReference(uint256 seed, uint256 nRaw, uint256 spreadRaw, uint256 fracRaw)
        public
    {
        seed = bound(seed, 1, 1e12);
        uint256 n = bound(nRaw, 100, 240);
        uint256 spread = bound(spreadRaw, 0, 60);
        _start();
        uint256 center = 300_000;              // $3,000.00
        T[] memory ts = _seat(seed, n, center, spread);
        // The price sits on a cent, half way between two cents, or anywhere between.
        uint256 frac = fracRaw % 3 == 0 ? 0 : fracRaw % 3 == 1 ? STEP / 2 : fracRaw % STEP;
        uint256 offCents = _rand(seed, 999_999) % (2 * spread + 21);
        uint256 price = (center + offCents - spread - 10) * STEP + frac;
        _settleAt(int256(price));
        _check(ts, price);
        _settleAll(ts);
        assertEq(g.prizesOwed(), 0, "credited prizes differ from what the draw owed");
        _assertBooks();
    }

    /// @dev One-sided fields at random: the price lands wholly above or wholly below every
    ///      prediction, by up to $50, so one side of the walk finds nothing at all.
    /// forge-config: default.fuzz.runs = 48
    /// forge-config: test.fuzz.runs = 48
    function testFuzz_aPriceOutsideTheFieldAgreesWithTheReference(uint256 seed, uint256 nRaw, uint256 spreadRaw)
        public
    {
        seed = bound(seed, 1, 1e12);
        uint256 n = bound(nRaw, 100, 240);
        uint256 spread = bound(spreadRaw, 0, 60);
        _start();
        uint256 center = 300_000;              // $3,000.00
        T[] memory ts = _seat(seed, n, center, spread);
        uint256 gap = 1 + _rand(seed, 777_777) % 5_000;
        uint256 frac = _rand(seed, 888_888) % STEP;
        uint256 price = _rand(seed, 999_999) % 2 == 0
            ? (center + spread + gap) * STEP + frac                // above every prediction
            : (center - spread - gap) * STEP + frac;               // below every prediction
        _settleAt(int256(price));
        _check(ts, price);
        _settleAll(ts);
        assertEq(g.prizesOwed(), 0, "credited prizes differ from what the draw owed");
        _assertBooks();
    }

    function test_everyTicketOnOnePrediction() public {
        _start();
        T[] memory ts = new T[](150);
        for (uint256 i; i < 150; i++) { ts[i].id = _buy(i, 300_000); ts[i].bucket = 300_000; ts[i].pos = i + 1; }
        _settleAt(int256(3_000e8 + 37));
        _check(ts, 3_000e8 + 37);
        // One bucket: the first buyer wins tier one (1% of 150 rounds down to one), the next five
        // tier two (cumulative 4% of 150 is six), the next nine tier three (cumulative 10% is fifteen).
        (uint64[3] memory b, uint32[3] memory p) = g.boundaries(1);
        assertEq(b[0], 300_000); assertEq(p[0], 1);
        assertEq(p[1], 6); assertEq(p[2], 15);
    }

    function test_anExactTieAcrossThePriceGoesBelow() public {
        _start();
        // 98 far tickets, then one above and one below at exactly the same distance.
        for (uint256 i; i < 98; i++) _buy(i, 100_000 + i);
        uint256 above = _buy(200, 300_001);
        uint256 below = _buy(201, 300_000);
        _settleAt(int256(300_000 * STEP + STEP / 2));
        (uint256 tb,) = g.tierOf(below);
        (uint256 ta,) = g.tierOf(above);
        assertEq(tb, 0, "below wins tier one");
        assertEq(ta, 1, "above, bought first, ranks second");
        // Tier one's line falls on the last (only) ticket of its bucket: the boundary is that
        // bucket and that ticket's id, not the next bucket.
        (uint64[3] memory bb, uint32[3] memory pp) = g.boundaries(1);
        assertEq(bb[0], 300_000);
        assertEq(pp[0], below);
    }

    function test_withinABucketTheFirstBuyerRanksFirst() public {
        _start();
        for (uint256 i; i < 98; i++) _buy(i, 100_000 + i);
        uint256 early = _buy(200, 300_000);
        uint256 late = _buy(201, 300_000);
        _settleAt(P0);
        (uint256 te,) = g.tierOf(early);
        (uint256 tl,) = g.tierOf(late);
        assertEq(te, 0);
        assertEq(tl, 1);
    }

    /// @dev Most of the field far above the price, at the ceiling: the walk has to cross the
    ///      whole empty range to reach the tenth ticket, and it does so in bounded calls.
    function test_aFieldParkedAtTheCeilingStillSettles() public {
        _start();
        T[] memory ts = new T[](100);
        for (uint256 i; i < 100; i++) {
            uint256 pred = i < 5 ? 300_000 + i : g.MAX_PREDICTION() - i;
            ts[i].id = _buy(i, pred);
            ts[i].bucket = pred;
            ts[i].pos = 1;
        }
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        g.settleDraw(rid);
        uint256 calls = 1 + _finishWalk();
        emit log_named_uint("settlement calls, field parked at the ceiling", calls);
        // Loose: GAS.md measures 2 calls. This guards against a walk that stops progressing.
        assertLe(calls, 12);
        _check(ts, uint256(P0));
    }

    /// @dev A price one step under the ceiling with the nearest tickets exactly at it: the walk's
    ///      upward scan must read the ceiling's own bucket.
    function test_ticketsAtTheCeilingAreRankedFromJustBelowIt() public {
        _start();
        uint256 max = g.MAX_PREDICTION();
        T[] memory ts = new T[](100);
        for (uint256 i; i < 100; i++) {
            uint256 pred = i < 10 ? max : 300_000 + i;
            ts[i].id = _buy(i, pred);
            ts[i].bucket = pred;
            ts[i].pos = i < 10 ? i + 1 : 1;                 // the ten at the ceiling, in buying order
        }
        uint256 price = (max - 1) * g.PRICE_STEP();
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(price), vm.getBlockTimestamp());
        g.settleDraw(rid);
        _finishWalk();
        _check(ts, price);
        (uint256 tier, ) = g.tierOf(ts[0].id);
        assertEq(tier, 0, "a ticket at the ceiling is nearest and wins tier one");
    }

    /// @dev A price above the ceiling: nothing above it is occupied, and the walk starts at the
    ///      ceiling rather than scanning down from the price.
    function test_aPriceAboveTheCeilingSettles() public {
        _start();
        T[] memory ts = new T[](100);
        for (uint256 i; i < 100; i++) {
            uint256 pred = g.MAX_PREDICTION() - i * 1000;
            ts[i].id = _buy(i, pred);
            ts[i].bucket = pred;
            ts[i].pos = 1;
        }
        uint256 price = (g.MAX_PREDICTION() + 5_000_000) * STEP;
        _settleAt(int256(price));
        _check(ts, price);
    }

    /// @dev Predictions from one cent up to $297, the price far above them.
    function test_predictionsAtTheFloorSettle() public {
        _start();
        T[] memory ts = new T[](100);
        for (uint256 i; i < 100; i++) {
            ts[i].id = _buy(i, 1 + i * 300);
            ts[i].bucket = 1 + i * 300;
            ts[i].pos = 1;
        }
        _settleAt(P0);
        _check(ts, uint256(P0));
    }

    // ── BullsEthCRE's matching rule ───────────────────────────────────────────

    /// @dev BullsEthCRE puts a ticket in tier i when diff <= cutoff_i, with cutoffs set by its
    ///      keeper. Given the cutoffs a keeper would submit for the same counts (the distance
    ///      of the k-th closest ticket), the two rules must agree on every ticket whose
    ///      distance differs from a cutoff. At a cutoff, BullsEthCRE admits every tied ticket;
    ///      BullsTF admits exactly the count, by bucket then buying order.
    /// forge-config: default.fuzz.runs = 32
    /// forge-config: test.fuzz.runs = 32
    function testFuzz_agreesWithBullsEthCreAwayFromTheCutoffs(uint256 seed, uint256 spreadRaw) public {
        seed = bound(seed, 1, 1e12);
        uint256 spread = bound(spreadRaw, 5, 400);
        _start();
        T[] memory ts = _seat(seed, 160, 300_000, spread);
        uint256 price = 3_000e8 + (_rand(seed, 7) % STEP);
        _settleAt(int256(price));
        uint256 n = ts.length;
        uint256[] memory d = new uint256[](n);
        for (uint256 i; i < n; i++) {
            uint256 v = ts[i].bucket * STEP;
            d[i] = v > price ? v - price : price - v;
        }
        // Sort distances to read the k-th.
        uint256[] memory s = new uint256[](n);
        for (uint256 i; i < n; i++) s[i] = d[i];
        for (uint256 i = 1; i < n; i++) {
            uint256 x = s[i]; uint256 j = i;
            while (j > 0 && s[j - 1] > x) { s[j] = s[j - 1]; j--; }
            s[j] = x;
        }
        uint256[3] memory c = g.winnerCounts(n);
        uint256[3] memory cut = [s[c[0] - 1], s[c[0] + c[1] - 1], s[c[0] + c[1] + c[2] - 1]];
        for (uint256 i; i < n; i++) {
            uint256 be = d[i] <= cut[0] ? 0 : d[i] <= cut[1] ? 1 : d[i] <= cut[2] ? 2 : 3;
            (uint256 tier,) = g.tierOf(ts[i].id);
            bool atCutoff = d[i] == cut[0] || d[i] == cut[1] || d[i] == cut[2];
            if (!atCutoff) assertEq(tier, be, "differs from BullsEthCRE away from a cutoff");
            else assertGe(tier, be, "BullsTF never ranks a tied ticket above BullsEthCRE's tier");
        }
    }

    /// @dev The BTC deployment's one-dollar step (1e8 feed units) through a whole draw: a field
    ///      clustered around $100,000, settled half a dollar between two predictions, against the
    ///      reference.
    /// forge-config: default.fuzz.runs = 24
    /// forge-config: test.fuzz.runs = 24
    function testFuzz_theWalkAgreesWithTheReferenceOnDollarSteps(uint256 seed) public {
        BullsSettings.Params memory p = BullsSettings.btcArbitrum(beneficiary);
        p.usdc = address(usdc); p.priceFeed = address(feed); p.sequencerFeed = address(seq);
        g = _deploy(p);
        assertEq(g.PRICE_STEP(), 1e8);
        _start();
        T[] memory ts = _seat(seed % 1_000 + 1, 150, 100_000, 60);
        uint256 price = 100_000 * 1e8 + 1e8 / 2;
        _settleAt(int256(price));
        _check(ts, price);
        _settleAll(ts);
        assertEq(g.prizesOwed(), 0);
        _assertBooks();
    }

    /// @dev The ticket scan is charged SCAN_WORD_UNITS (4) a word against WALK_BUDGET (1,200) a
    ///      call. 5,250 tickets far from the price, then 1,000 on it: the cut falls inside the
    ///      second group, so the scan reads about 735 words (5,874 ids, eight to a word) before it
    ///      finds the last winner. At four units a word that is about 2,900 units, the settle
    ///      call plus two more; at three it would fit the settle call and one more, at five it
    ///      would need a third more, at one the settle call alone. The call count pins the charge.
    function test_theScanIsChargedFourUnitsAWord() public {
        assertEq(g.WALK_BUDGET(), 1_200);
        _start();
        uint256 px = 300_000;
        for (uint256 i; i < 5_250; i++) _buy(i, px + 50_000);
        for (uint256 i = 5_250; i < 6_250; i++) _buy(i, px);
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(int256(px) * 1e6, vm.getBlockTimestamp());
        g.settleDraw(rid);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.SETTLING), "the scan does not fit one call");
        assertEq(_finishWalk(), 2, "at four units a word it takes the settle call and two more");
        _assertBooks();
    }
}

/// @notice A deployment with winners at a quarter of the field, the most the constructor allows:
///         the counts, every ticket's tier and the books after a draw of 400 tickets.
contract QuarterWinnersTest is Base {
    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.e.t3WinBps = 2_100;   // 1% + 3% + 21% = 25%
    }

    function test_aQuarterOfTheFieldWins() public {
        _start();
        uint256 n = 400;
        for (uint256 i = 1; i <= n; i++) _buy(i, 300_000 + i * 7);
        _settleAt(int256(300_000 + 1_400) * 1e6);
        _finishWalk();
        uint256 ep = g.currentEpoch() - 1;
        (, BullsTF.Status st, , , , uint256[3] memory ph) = g.epochInfo(ep);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        uint256[3] memory c = g.winnerCounts(n);
        assertEq(c[0] + c[1] + c[2], n / 4, "a quarter win");
        assertEq(c[0], 4); assertEq(c[1], 12); assertEq(c[2], 84);
        uint256[4] memory seen;
        for (uint256 id = 1; id <= n; id++) { (uint256 t,) = g.tierOf(id); seen[t]++; }
        assertEq(seen[0], c[0]); assertEq(seen[1], c[1]); assertEq(seen[2], c[2]);
        assertEq(g.prizesOwed(), ph[0] * c[0] + ph[1] * c[1] + ph[2] * c[2]);
        _assertBooks();
    }
}
