// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {SeasonArcCopy} from "../script/SeasonArcCopy.sol";
import {MockUSDC, MockFeed, MockSequencer} from "./Mocks.sol";

/// @notice The invariant campaign of Invariants.t.sol, run with free tickets and changed picks:
///         free-ticket claims and pick changes join the random calls. By default it runs a gate at
///         11 draws and one free ticket a draw, with a late-entry price on as well; subclasses in
///         test/FreeGate.t.sol run the same campaign under other rules.
/// @notice Drives the game's buying, settling, crediting, claiming, treasury, stall, donation and
///         sequencer actions in random order; claimResidue runs in the final drain.
contract HandlerLR is Test {
    BullsTF public g;
    MockUSDC public usdc;
    MockFeed public feed;
    MockSequencer public seq;
    address public owner;
    uint256 public constant WALLETS = 300;
    uint256 public donated;
    uint256 public surplusTaken;
    uint256 public calls;
    // Coverage: how often the campaign reached each outcome.
    uint256 public resolved;
    uint256 public cancelled;
    uint256 public stalls;
    uint256 public sweeps;
    uint256 public walks;
    uint256 public lateResolved;     // draws resolved from draw 21 on, where the late price applies

    uint256 public freeClaims;
    uint256 public panics;           // arithmetic or array panics seen; the invariants require none

    /// @dev A refusal the game means (WrongPhase, PicksClosed and the rest) is expected here; an
    ///      arithmetic or array panic is not. The calls below swallow refusals and count panics.
    ///      A revert inside a handler would only be a discarded call to the campaign, so the count
    ///      is what the invariants read.
    function _noPanic(bytes memory err) internal {
        if (err.length >= 4) {
            bytes4 sel;
            assembly { sel := mload(add(err, 32)) }
            if (sel == 0x4e487b71) panics++;
        }
    }

    function _countResolved(uint256 epoch) internal {
        (uint256 draw, BullsTF.Status st, , , , ) = g.epochInfo(epoch);
        if (st != BullsTF.Status.RESOLVED) return;
        resolved++;
        if (draw >= 21) lateResolved++;
    }

    constructor(BullsTF g_, MockUSDC u, MockFeed f, MockSequencer s, address o) {
        g = g_; usdc = u; feed = f; seq = s; owner = o;
    }

    function wallet(uint256 i) public pure returns (address) { return address(uint160(0xC0000000 + i)); }

    function _slot() internal view returns (uint256 slot) { (, , slot, , , ) = g.epochInfo(g.currentEpoch()); }

    function buy(uint256 seed, uint256 count, uint256 predSeed, bool winnings) external {
        calls++;
        count = bound(count, 1, 160);
        for (uint256 i; i < count; i++) {
            address w = wallet((seed % WALLETS + i) % WALLETS);
            uint256 cost = g.quoteTicket(w);
            if (!winnings) {
                usdc.mint(w, cost);
                vm.prank(w);
                usdc.approve(address(g), type(uint256).max);
            }
            uint256 r = uint256(keccak256(abi.encode(predSeed, i)));
            // One buy in twenty predicts far off, near the ceiling; in one batch in five, nearly
            // every buy does, so those draws hold most of their field far off and their walks
            // cross the empty range and span calls.
            bool far = predSeed % 5 == 0 ? r % 20 != 0 : r % 20 == 0;
            uint256 pred = far ? g.MAX_PREDICTION() - r % 1_000 : 299_000 + r % 2_000;
            vm.prank(w);
            if (winnings) { try g.buyTicketWithWinnings(pred) {} catch (bytes memory e) { _noPanic(e); } }
            else { try g.buyTicket(pred) {} catch (bytes memory e) { _noPanic(e); } }
        }
    }

    function warp(uint256 secs) external {
        calls++;
        vm.warp(vm.getBlockTimestamp() + bound(secs, 1 minutes, 5 days));
    }

    /// @dev Nobody acts for 10 to 20 days, so the stall hatch can open.
    function quiet(uint256 secs) external {
        calls++;
        vm.warp(vm.getBlockTimestamp() + bound(secs, 10 days, 20 days));
    }

    /// @dev Settles with the first round at or after the slot, publishing one if none exists.
    function settle(uint256 answerSeed) external {
        calls++;
        if (g.phase() != BullsTF.Phase.OPEN) return;
        uint256 slot = _slot();
        if (vm.getBlockTimestamp() < slot) return;
        uint80 id = feed.latestId();
        (, , , uint256 at, ) = feed.getRoundData(id);
        if (at < slot) {
            id = feed.push(int256(2_990e8 + (answerSeed % 20e8)), vm.getBlockTimestamp());
        } else {
            // Walk back to the first round at or after the slot.
            while (true) {
                try feed.getRoundData(id - 1) returns (uint80, int256, uint256, uint256 prev, uint80) {
                    if (prev < slot) break;
                    id = id - 1;
                } catch { break; }
            }
        }
        uint256 ep = g.currentEpoch();
        try g.settleDraw(id) {
            (, BullsTF.Status st, , , , ) = g.epochInfo(ep);
            if (st == BullsTF.Status.REFUNDED) cancelled++;
            if (g.phase() == BullsTF.Phase.SETTLING) walks++;
            else _countResolved(ep);
        } catch (bytes memory e) { _noPanic(e); }
    }

    function continueSettle() external {
        calls++;
        if (g.phase() == BullsTF.Phase.SETTLING) {
            uint256 ep = g.currentEpoch();
            try g.continueSettle() {
                if (g.phase() != BullsTF.Phase.SETTLING) _countResolved(ep);
            } catch (bytes memory e) { _noPanic(e); }
        }
    }

    function settleTickets(uint256 from, uint256 len) external {
        calls++;
        uint256 total = g.ticketCount();
        if (total == 0) return;
        from = bound(from, 1, total);
        len = bound(len, 1, 400);
        uint256 to = from + len - 1 > total ? total : from + len - 1;
        uint256[] memory ids = new uint256[](to - from + 1);
        for (uint256 i; i < ids.length; i++) ids[i] = from + i;
        try g.settleTickets(ids) {} catch (bytes memory e) { _noPanic(e); }
    }

    function claim(uint256 seed) external {
        calls++;
        address w = wallet(seed % WALLETS);
        vm.prank(w);
        try g.claimPrize() {} catch (bytes memory e) { _noPanic(e); }
    }

    function claimSweep(uint256 seed) external {
        calls++;
        address w = wallet(seed % WALLETS);
        vm.prank(w);
        try g.claimSweep() { sweeps++; } catch (bytes memory e) { _noPanic(e); }
    }

    function withdrawTreasury(uint256 amount) external {
        calls++;
        uint256 bal = g.treasuryBalance();
        if (bal == 0) return;
        vm.prank(owner);
        try g.withdrawTreasury(bound(amount, 1, bal), owner) {} catch (bytes memory e) { _noPanic(e); }
    }

    function closeStalled() external {
        calls++;
        try g.closeStalledGame() { stalls++; } catch (bytes memory e) { _noPanic(e); }
    }

    function claimResidue() external {
        calls++;
        uint256 owedBefore = g.beneficiaryOwed();
        uint256 before = usdc.balanceOf(g.BENEFICIARY());
        try g.claimResidue() {
            uint256 paid = usdc.balanceOf(g.BENEFICIARY()) - before;
            if (paid > owedBefore) surplusTaken += paid - owedBefore;
        } catch (bytes memory e) { _noPanic(e); }
    }

    uint256 public pickChanges;

    /// @dev Changes the pick of one of the latest tickets, as its owner.
    function changePick(uint256 seed, uint256 predSeed) external {
        calls++;
        uint256 n = g.ticketCount();
        if (n == 0) return;
        uint256 id = n - seed % (n < 200 ? n : 200);
        (address owner, , , , , ) = g.tickets(id);
        if (owner == address(0)) return;
        uint256 pred = predSeed % 3 == 0 ? g.MAX_PREDICTION() - predSeed % 1_000 : 299_000 + predSeed % 2_000;
        vm.prank(owner);
        try g.changePick(id, pred) { pickChanges++; } catch (bytes memory e) { _noPanic(e); }
    }

    function claimFree(uint256 seed, uint256 count, uint256 predSeed) external {
        calls++;
        address w = wallet(seed % WALLETS);
        uint256 due = g.freeTicketsFor(w);
        if (due == 0) return;
        count = bound(count, 1, due);
        uint256[] memory preds = new uint256[](count);
        for (uint256 i; i < count; i++) preds[i] = 299_000 + uint256(keccak256(abi.encode(predSeed, i))) % 2_000;
        vm.prank(w);
        try g.claimFreeTickets(preds) { freeClaims++; } catch (bytes memory e) { _noPanic(e); }
    }

    function donate(uint256 amount) external {
        calls++;
        amount = bound(amount, 1, 50e6);
        usdc.mint(address(g), amount);
        donated += amount;
    }

    function sequencer(bool down) external {
        calls++;
        if (down) seq.setDown();
        else seq.setUp(vm.getBlockTimestamp() > 2 hours ? vm.getBlockTimestamp() - 2 hours : 1);
    }

    /// @notice Takes the game to an end and makes every claim.
    function drainAll() external {
        seq.setUp(1);
        for (uint256 guard; guard < 400 && g.phase() != BullsTF.Phase.ENDED; guard++) {
            if (g.phase() == BullsTF.Phase.SETTLING) { g.continueSettle(); continue; }
            vm.warp(vm.getBlockTimestamp() + 20 days);
            try g.closeStalledGame() {} catch (bytes memory e) {
                _noPanic(e);
                this.settle(guard);
            }
        }
        uint256 total = g.ticketCount();
        for (uint256 from = 1; from <= total; from += 500) {
            uint256 to = from + 499 > total ? total : from + 499;
            uint256[] memory ids = new uint256[](to - from + 1);
            for (uint256 i; i < ids.length; i++) ids[i] = from + i;
            g.settleTickets(ids);
        }
        for (uint256 i; i < WALLETS; i++) {
            vm.startPrank(wallet(i));
            try g.claimPrize() {} catch (bytes memory e) { _noPanic(e); }
            try g.claimSweep() {} catch (bytes memory e) { _noPanic(e); }
            vm.stopPrank();
        }
        this.claimResidue();
        uint256 bal = g.treasuryBalance();
        if (bal > 0) { vm.prank(owner); g.withdrawTreasury(bal, owner); }
    }
}

contract InvariantsLateRulesTest is Test {
    BullsTF internal g;
    MockUSDC internal usdc;
    MockFeed internal feed;
    MockSequencer internal seq;
    HandlerLR internal h;
    address internal owner = makeAddr("owner");

    function setUp() public {
        vm.warp(1_700_000_000);
        // The shipping SeasonArc, placed before any prank: placing it is a call, and a prank or
        // expected revert set for a deploy would otherwise land on it.
        SeasonArcCopy.place();
        usdc = new MockUSDC();
        feed = new MockFeed("ETH / USD");
        seq = new MockSequencer();
        seq.setUp(1);
        feed.push(3_000e8, vm.getBlockTimestamp());
        BullsSettings.Params memory p = BullsSettings.ethBase(makeAddr("beneficiary"));
        p.usdc = address(usdc); p.priceFeed = address(feed); p.sequencerFeed = address(seq);
        p.l = _rules();
        // A late-entry price on as well (from draw 21 of 30, 2.25x for 10 or fewer draws played),
        // which the shipped settings leave off; a subclass's _tweak may turn it off again.
        p.e.lateFromPct = 69;
        p.e.lateBelowBps = 3_450;
        p.e.lateMultBps = 22_500;
        _tweak(p);
        vm.prank(owner);
        g = BullsSettings.deploy(p);
        vm.prank(owner);
        g.startGame(vm.getBlockTimestamp() + 3 days);
        h = new HandlerLR(g, usdc, feed, seq, owner);
        targetContract(address(h));
        // Weighted by repetition: buying, time and settling dominate, as they do in a season.
        // Silence and the stall close are one in forty each, since after a close every later call
        // in the run does nothing; most runs then reach deep into a season first.
        bytes4[] memory sel = new bytes4[](46);
        uint256 k;
        k = _fill(sel, k, HandlerLR.buy.selector, 8);
        k = _fill(sel, k, HandlerLR.warp.selector, 6);
        k = _fill(sel, k, HandlerLR.settle.selector, 6);
        k = _fill(sel, k, HandlerLR.continueSettle.selector, 4);
        k = _fill(sel, k, HandlerLR.settleTickets.selector, 3);
        k = _fill(sel, k, HandlerLR.claim.selector, 3);
        k = _fill(sel, k, HandlerLR.withdrawTreasury.selector, 2);
        k = _fill(sel, k, HandlerLR.claimSweep.selector, 2);
        k = _fill(sel, k, HandlerLR.donate.selector, 2);
        k = _fill(sel, k, HandlerLR.sequencer.selector, 2);
        k = _fill(sel, k, HandlerLR.closeStalled.selector, 1);
        k = _fill(sel, k, HandlerLR.quiet.selector, 1);
        k = _fill(sel, k, HandlerLR.claimFree.selector, 3);
        k = _fill(sel, k, HandlerLR.changePick.selector, 3);
        require(k == sel.length, "selector weights");
        targetSelector(FuzzSelector({addr: address(h), selectors: sel}));
    }

    /// @dev The free-ticket rules under test, a gate at 11 draws and one free ticket a draw; a
    ///      subclass runs the same campaign under others.
    function _rules() internal virtual returns (BullsTF.FreeRules memory) {
        return BullsTF.FreeRules({ freeMax: 1, freeFrom: 11, freeStep: 0 });
    }

    function _tweak(BullsSettings.Params memory p) internal virtual {}

    function _fill(bytes4[] memory sel, uint256 k, bytes4 s, uint256 times) internal pure returns (uint256) {
        for (uint256 i; i < times; i++) sel[k++] = s;
        return k;
    }

    /// @dev Every invariant after every call, in one campaign.
    function invariant_all() public view {
        assertEq(h.panics(), 0, "the game panicked");
        _theBooksBalanceExactly();
        _owedMatchesTheTickets();
        _phaseShapes();
    }

    /// @dev The books are exact: the contract holds what it has allocated, plus whatever was
    ///      sent to it uninvited and not yet paid on as residue.
    function _theBooksBalanceExactly() internal view {
        (uint256 held, uint256 owed, bool ok) = g.solvency();
        assertTrue(ok);
        assertEq(held, owed + h.donated() - h.surplusTaken());
    }

    /// @dev What is owed to unsettled tickets is exactly the prizes and refunds they carry, and
    ///      what is credited is exactly what the players hold.
    function _owedMatchesTheTickets() internal view {
        uint256 total = g.ticketCount();
        uint256 prizes;
        uint256 refunds;
        for (uint256 id = 1; id <= total; id++) {
            (, uint32 ep, , bool settled, , uint64 paid) = g.tickets(id);
            if (settled) continue;
            (, BullsTF.Status st, , , , ) = g.epochInfo(ep);
            if (st == BullsTF.Status.RESOLVED) { (, uint256 prize) = g.tierOf(id); prizes += prize; }
            else if (st == BullsTF.Status.REFUNDED) refunds += paid;
        }
        // A walk under way has already counted its draw's prizes as owed; its tickets cannot be
        // read for a tier until the walk resolves, so the draw's owed total comes from its
        // prize per winner and its winner counts.
        if (g.phase() == BullsTF.Phase.SETTLING) {
            (, , , uint256 n, , uint256[3] memory ph) = g.epochInfo(g.currentEpoch());
            uint256[3] memory c = g.winnerCounts(n - g.freeTicketsIn(g.currentEpoch()));
            prizes += ph[0] * c[0] + ph[1] * c[1] + ph[2] * c[2];
        }
        assertEq(g.prizesOwed(), prizes, "prizes owed");
        assertEq(g.refundsOwed(), refunds, "refunds owed");
        uint256 credited;
        for (uint256 i; i < h.WALLETS(); i++) { (, , , , , , , uint256 c) = g.players(h.wallet(i)); credited += c; }
        assertEq(g.totalUnclaimed(), credited, "credited");
    }

    /// @dev Escrow belongs only to an open draw; an ended game holds no pot; the draw number
    ///      stays within the season.
    function _phaseShapes() internal view {
        BullsTF.Phase ph = g.phase();
        if (ph != BullsTF.Phase.OPEN && ph != BullsTF.Phase.SETTLING) {
            assertEq(g.treasuryEscrow(), 0);
        }
        if (ph == BullsTF.Phase.ENDED) assertEq(g.prizePot(), 0);
        assertLe(g.currentDraw(), g.TOTAL_DRAWS());
    }

    /// @dev A structured campaign alongside the random one: draws of random size (some under
    ///      the minimum, some with far-off predictions that make the walk span calls), random
    ///      partial claims, sequencer outages, and now and then 10 to 20 days of silence. Every
    ///      invariant is checked after every step, and the game is then drained to zero.
    /// forge-config: default.fuzz.runs = 24
    /// forge-config: test.fuzz.runs = 24
    function testFuzz_structuredSeasons(uint256 seed) public {
        for (uint256 step; step < 60 && g.phase() != BullsTF.Phase.ENDED; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            h.buy(r, r % 8 == 0 ? 40 + r % 60 : 100 + r % 60, r >> 8, false);
            if (r % 7 == 0) h.buy(r >> 16, 10, r >> 24, true);
            if (r % 3 == 1) h.claimFree(r >> 72, r >> 80, r >> 88);
            for (uint256 j; j < 6; j++) h.changePick(r >> (j + 40), r >> (j + 60));
            this.invariant_all();
            if (r % 11 == 0) h.sequencer(true);
            if (r % 41 == 0) h.quiet(r);
            else h.warp(3 days);
            h.settle(r >> 32);
            h.sequencer(false);
            h.settle(r >> 32);
            for (uint256 c; g.phase() == BullsTF.Phase.SETTLING; c++) {
                require(c < 5_000, "walk does not finish");
                h.continueSettle();
            }
            this.invariant_all();
            h.settleTickets(r >> 40, 200);
            h.claim(r >> 48);
            h.claim(r >> 56);
            if (r % 5 == 0) h.withdrawTreasury(r);
            if (r % 13 == 0) h.donate(r);
            h.closeStalled();
            h.claimSweep(r >> 64);
            if (r % 3 == 0) h.claimFree(r >> 72, r >> 80, r >> 88);
            this.invariant_all();
        }
        emit log_named_uint("draws resolved", h.resolved());
        emit log_named_uint("draws cancelled", h.cancelled());
        emit log_named_uint("multi-call walks", h.walks());
        emit log_named_uint("stall closes", h.stalls());
        emit log_named_uint("late draws resolved", h.lateResolved());
        // A season can legitimately end with no draw resolved: an under-filled first draw followed
        // by a long silence is stall-closed. So the floor is that something happened.
        assertGt(h.resolved() + h.cancelled() + h.stalls(), 0, "the campaign did something");
        afterInvariant();
    }

    /// @dev Coverage: a structured season reaches the late draws, where free tickets are
    ///      claimed, with every invariant checked on the way.
    function test_structuredSeasonReachesTheLateRules() public {
        for (uint256 seed = 1; seed <= 6 && h.freeClaims() == 0; seed++) {
            // Fixed seeds: one structured season each until one reaches the late draws.
            testFuzz_structuredSeasonsNoDrain(seed);
        }
        emit log_named_uint("free-ticket claims", h.freeClaims());
        emit log_named_uint("pick changes", h.pickChanges());
        emit log_named_uint("late draws resolved", h.lateResolved());
        assertGt(h.pickChanges(), 0, "picks changed");
        assertGt(h.lateResolved(), 0, "late draws reached");
        assertGt(h.freeClaims(), 0, "free tickets claimed");
        afterInvariant();
    }

    /// @dev The structured season's steps without the final drain, for the coverage test.
    function testFuzz_structuredSeasonsNoDrain(uint256 seed) internal {
        for (uint256 step; step < 60 && g.phase() != BullsTF.Phase.ENDED; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            h.buy(r, 100 + r % 60, r >> 8, false);
            if (r % 3 == 0) h.buy(r >> 12, 20, r >> 20, false);
            // Claims while the draw is open and its buyers hold paid tickets, as well as after
            // the settle below: under a played-draws gate free tickets come only alongside one.
            for (uint256 j; j < 12; j++) h.claimFree(r >> (j + 4), r >> (j + 12), r >> (j + 20));
            for (uint256 j; j < 8; j++) h.changePick(r >> (j + 30), r >> (j + 50));
            h.warp(3 days);
            h.settle(r >> 32);
            for (uint256 c; g.phase() == BullsTF.Phase.SETTLING; c++) {
                require(c < 5_000, "walk does not finish");
                h.continueSettle();
            }
            this.invariant_all();
            h.settleTickets(r >> 40, 200);
            h.claim(r >> 48);
            for (uint256 j; j < 12; j++) h.claimFree(r >> j, r >> (j + 8), r >> (j + 16));
            this.invariant_all();
        }
    }

    /// @dev Nothing is stuck: from wherever the campaign left it, the game can be ended, every
    ///      claim made, and the contract emptied.
    function afterInvariant() public {
        emit log_named_uint("calls", h.calls());
        emit log_named_uint("draws resolved", h.resolved());
        emit log_named_uint("draws cancelled", h.cancelled());
        emit log_named_uint("multi-call walks", h.walks());
        emit log_named_uint("stall closes", h.stalls());
        emit log_named_uint("late draws resolved", h.lateResolved());
        emit log_named_uint("sweep claims", h.sweeps());
        emit log_named_uint("tickets", g.ticketCount());
        emit log_named_uint("free-ticket claims", h.freeClaims());
        h.drainAll();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED), "ended");
        assertEq(g.prizesOwed(), 0, "prizes");
        assertEq(g.refundsOwed(), 0, "refunds");
        assertEq(g.totalUnclaimed(), 0, "credits");
        assertEq(g.sweepPool(), 0, "sweep");
        assertEq(g.beneficiaryOwed(), 0, "beneficiary");
        assertEq(usdc.balanceOf(address(g)), 0, "money left in the contract");
    }
}
