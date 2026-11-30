// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {SeasonArcCopy} from "../script/SeasonArcCopy.sol";
import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {MockFeed, MockProxy, RawBounds} from "./Mocks.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

interface AggregatorMinMax {
    function minAnswer() external view returns (int192);
    function maxAnswer() external view returns (int192);
}

/// @notice Exposes BullsTF's pinned read.
contract BullsHarness is BullsTF {
    constructor(BullsSettings.Params memory p) BullsTF(
        p.usdc, p.priceFeed, p.sequencerFeed, p.beneficiary, p.ticketPrice, p.totalDraws,
        p.openingBps, p.maxField, p.minField, p.maxPerWallet, p.priceStep, p.maxPrediction, p.t, p.e, p.l
    ) {}

    function readPinned(uint80 roundId, uint256 slot) external view returns (uint256) {
        return _readPinnedPrice(roundId, slot);
    }
}

/// @notice BullsEthCRE v1.17's _readPinnedPrice, copied from github.com/DYBL777/BullsEthCRE at
///         commit eb29b10 (src/BullsEthCRE.sol), with the slot passed in where the original
///         computes it from lastDrawTimestamp + DRAW_COOLDOWN, and its answeredInRound check
///         behind a switch: on, it is the original; off, it reads the round as BullsTF does.
contract BullsEthCrePinned {
    uint256 internal constant PINNED_ROUND_TOLERANCE = 1 hours;

    function readPinned(address feedAddr, uint80 roundId, uint256 slot, bool readAnswered)
        external
        view
        returns (int256)
    {
        AggregatorV3Interface feed = AggregatorV3Interface(feedAddr);
        try feed.getRoundData(roundId) returns (
            uint80 rid, int256 price, uint256, uint256 updatedAt, uint80 answeredInRound
        ) {
            if (rid != roundId) return 0;
            if (price <= 0) return 0;
            if (updatedAt == 0) return 0;
            if (updatedAt > block.timestamp) return 0;
            if (updatedAt < slot) return 0;            // round predates the slot
            if (readAnswered && answeredInRound < rid) return 0;
            try AggregatorMinMax(feedAddr).minAnswer() returns (int192 mn) { if (price <= int256(mn)) return 0; } catch {}
            try AggregatorMinMax(feedAddr).maxAnswer() returns (int192 mx) { if (mx > 0 && price >= int256(mx)) return 0; } catch {}

            bool provedFirst = false;
            if (roundId > 0) {
                try feed.getRoundData(roundId - 1) returns (uint80, int256, uint256, uint256 prevUpdatedAt, uint80) {
                    if (prevUpdatedAt != 0) {
                        if (prevUpdatedAt >= slot) return 0;
                        provedFirst = true;
                    }
                } catch {}
            }
            if (!provedFirst && updatedAt > slot + PINNED_ROUND_TOLERANCE) return 0;
            return price;
        } catch { return 0; }
    }
}

/**
 * @notice Settlement-price differential: on the same feed history, slot and round id, read
 *         directly rather than through a proxy (so both read the bounds from the same address),
 *         BullsTF's pinned read returns exactly what BullsEthCRE's returns with its
 *         answeredInRound check off, and differs from the original only on a round whose
 *         answeredInRound is behind its id. Plus the unit cases the rule exists for.
 *         PinnedProxyTest below covers the other change, the bounds read through a proxy.
 */
contract PinnedTest is Base {
    BullsHarness internal h;
    BullsEthCrePinned internal be;

    function setUp() public override {
        super.setUp();
        BullsSettings.Params memory p = _params();
        SeasonArcCopy.place();
        h = new BullsHarness(p);
        be = new BullsEthCrePinned();
    }

    function _r(uint256 seed, uint256 i) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode(seed, i)));
    }

    /// forge-config: default.fuzz.runs = 2000
    /// forge-config: test.fuzz.runs = 2000
    function testFuzz_samePriceAsBullsEthCre(uint256 seed) public {
        uint256 t0 = vm.getBlockTimestamp();
        uint256 n1 = 1 + _r(seed, 1) % 6;
        uint256 n2 = _r(seed, 2) % 4;
        uint256 at = t0;
        uint80[] memory ids = new uint80[](n1 + n2 + 1);
        ids[0] = feed.latestId();
        for (uint256 i; i < n1; i++) {
            at += 1 + _r(seed, 10 + i) % 3 hours;
            ids[1 + i] = feed.push(int256(1 + _r(seed, 20 + i) % 5_000e8), at);
        }
        if (n2 > 0) {
            feed.newPhase();
            for (uint256 i; i < n2; i++) {
                at += 1 + _r(seed, 30 + i) % 3 hours;
                ids[1 + n1 + i] = feed.push(int256(1 + _r(seed, 40 + i) % 5_000e8), at);
            }
        }
        uint256 mode = _r(seed, 50) % 6;
        if (mode == 1) feed.setMissingReturnsZeros(true);
        if (mode == 2) feed.setBounds(int192(int256(100e8)), int192(int256(4_000e8)));
        if (mode == 3) feed.setRaw(ids[_r(seed, 51) % ids.length], int256(3_000e8), at, 0);
        if (mode == 4) feed.setRaw(ids[_r(seed, 52) % ids.length], -1, at, ids[0]);
        vm.warp(at + _r(seed, 60) % 4 hours);
        uint256 slot = t0 + _r(seed, 61) % (at - t0 + 2 hours);
        uint80 pick = _r(seed, 62) % 5 == 0
            ? uint80(_r(seed, 63) % (uint256(feed.latestId()) + 3))
            : ids[_r(seed, 64) % ids.length];
        int256 want = be.readPinned(address(feed), pick, slot, false);
        uint256 got = h.readPinned(pick, slot);
        uint256 expect = uint256(want > 0 ? want : int256(0));
        // BullsTF also refuses an older phase's round published once the next phase had begun.
        if (expect != 0 && _publishedAfterTheNextPhaseBegan(pick)) expect = 0;
        assertEq(got, expect);
        int256 original = be.readPinned(address(feed), pick, slot, true);
        if (original != want) {
            (, , , , uint80 answeredInRound) = feed.getRoundData(pick);
            assertLt(answeredInRound, pick, "the reads differ only on answeredInRound");
        }
    }

    function _publishedAfterTheNextPhaseBegan(uint80 id) internal view returns (bool) {
        uint16 next = uint16(uint256(id) >> 64) + 1;
        (, , , uint256 at, ) = feed.getRoundData(id);
        try feed.getRoundData(feed.idFor(next, 1)) returns (uint80, int256, uint256, uint256 nextAt, uint80) {
            return nextAt != 0 && at >= nextAt;
        } catch {
            return false;
        }
    }

    function test_anOlderPhaseCountsOnlyUntilTheNextPhaseBegins() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        feed.push(2_990e8, slot - 10);
        uint80 old1 = feed.push(3_000e8, slot + 5);
        feed.newPhase();
        uint80 new1 = feed.push(3_100e8, slot + 50);
        vm.warp(slot + 60);
        assertEq(h.readPinned(old1, slot), 3_000e8, "published before the next phase began");
        // The old aggregator republishes the same round id later than the new phase's start.
        feed.setRaw(old1, 3_000e8, slot + 50, old1);
        assertEq(h.readPinned(old1, slot), 0, "at the next phase's first round: superseded");
        feed.setRaw(old1, 3_000e8, slot + 49, old1);
        assertEq(h.readPinned(old1, slot), 3_000e8, "one second before it");
        // The new phase's first round cannot be proven not first, so it counts inside the hour:
        // the residual of KNOWN_ISSUES 6.
        assertEq(h.readPinned(new1, slot), 3_100e8);
    }

    function test_withNoNextPhaseTheOverlapRuleDoesNothing() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        feed.push(2_990e8, slot - 10);
        uint80 first = feed.push(3_000e8, slot);
        vm.warp(slot + 1);
        feed.setMissingReturnsZeros(true);
        assertEq(h.readPinned(first, slot), 3_000e8, "missing rounds read as zeros");
        feed.setMissingReturnsZeros(false);
        assertEq(h.readPinned(first, slot), 3_000e8, "missing rounds revert");
    }

    function test_onlyTheFirstRoundAtOrAfterTheSlotSettles() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        uint80 before = feed.push(2_990e8, slot - 1);
        uint80 first = feed.push(3_000e8, slot);
        uint80 second = feed.push(3_010e8, slot + 50);
        vm.warp(slot + 60);
        assertEq(h.readPinned(before, slot), 0, "before the slot");
        assertEq(h.readPinned(first, slot), 3_000e8);
        assertEq(h.readPinned(second, slot), 0, "not the first");
    }

    /// @dev A feed answering for another round than the one asked for is refused.
    function test_aRoundTheFeedDoesNotEchoIsRefused() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        feed.push(2_990e8, slot - 1);
        uint80 first = feed.push(3_000e8, slot);
        vm.warp(slot + 60);
        assertEq(h.readPinned(first, slot), 3_000e8);
        vm.mockCall(
            address(feed),
            abi.encodeWithSelector(MockFeed.getRoundData.selector, first),
            abi.encode(first + 1, int256(3_000e8), slot, slot, first + 1)
        );
        assertEq(h.readPinned(first, slot), 0, "answered for another round");
        vm.clearMockedCalls();
    }

    function test_acrossAPhaseChangeAOneHourWindowApplies() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        feed.push(2_990e8, slot - 10);
        feed.newPhase();
        uint80 first = feed.push(3_000e8, slot + 1 hours);
        vm.warp(slot + 2 hours);
        assertEq(h.readPinned(first, slot), 3_000e8, "inside the window");
        uint80 late;
        feed.newPhase();
        late = feed.push(3_000e8, slot + 1 hours + 1);
        assertEq(h.readPinned(late, slot), 0, "outside the window, firstness unproven");
    }

    /// @dev Chainlink marks answeredInRound deprecated. A round reporting it behind its own id, or
    ///      as zero, settles like any other first round at or after the slot.
    function test_answeredInRoundIsNotRead() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        uint80 id = feed.push(3_000e8, slot);
        feed.setRaw(id, 3_000e8, slot, id - 1);
        vm.warp(slot + 1);
        assertEq(h.readPinned(id, slot), 3_000e8);
        feed.setRaw(id, 3_000e8, slot, 0);
        assertEq(h.readPinned(id, slot), 3_000e8);
        assertEq(be.readPinned(address(feed), id, slot, true), 0, "BullsEthCRE's read refuses it");
    }

    function test_anAnswerAtTheAggregatorMaximumIsRefused() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        feed.setBounds(int192(int256(1_000e8)), int192(int256(3_000e8)));
        uint80 id = feed.push(3_000e8, slot);
        vm.warp(slot + 1);
        assertEq(h.readPinned(id, slot), 0);
    }

    function test_anAnswerAtTheAggregatorMinimumIsRefused() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        feed.setBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        uint80 id = feed.push(3_000e8, slot);
        vm.warp(slot + 1);
        assertEq(h.readPinned(id, slot), 0, "at the minimum");
        feed.setBounds(int192(int256(2_999e8)), int192(int256(9_000e8)));
        assertEq(h.readPinned(id, slot), 3_000e8, "above it");
    }

    function test_aRoundFromTheFutureIsRefused() public {
        uint256 slot = vm.getBlockTimestamp() + 100;
        uint80 id = feed.push(3_000e8, slot + 1_000);
        vm.warp(slot + 10);
        assertEq(h.readPinned(id, slot), 0);
    }
}

/**
 * @notice The answer bounds behind a proxy. A real Chainlink proxy has no minAnswer or maxAnswer;
 *         the bounds live on the aggregator it points at, read through `aggregator()`.
 */
contract PinnedProxyTest is Base {
    MockProxy internal proxy;
    BullsHarness internal h;

    function setUp() public override {
        super.setUp();
        proxy = new MockProxy(feed);
        BullsSettings.Params memory p = _params();
        p.priceFeed = address(proxy);
        SeasonArcCopy.place();
        h = new BullsHarness(p);
    }

    function _round(int256 answer) internal returns (uint80 id, uint256 slot) {
        slot = vm.getBlockTimestamp() + 100;
        id = feed.push(answer, slot);
        vm.warp(slot + 1);
    }

    function test_throughAProxyTheAggregatorsMinimumIsRefused() public {
        feed.setBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 0, "at the minimum");
        feed.setBounds(int192(int256(2_999e8)), int192(int256(9_000e8)));
        assertEq(h.readPinned(id, slot), 3_000e8, "above it");
    }

    function test_throughAProxyTheAggregatorsMaximumIsRefused() public {
        feed.setBounds(int192(int256(1_000e8)), int192(int256(3_000e8)));
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 0, "at the maximum");
        feed.setBounds(int192(int256(1_000e8)), int192(int256(3_001e8)));
        assertEq(h.readPinned(id, slot), 3_000e8, "below it");
    }

    function test_aMaximumOfZeroIsNoCeiling() public {
        feed.setBounds(0, 0);
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 3_000e8);
    }

    function test_anAggregatorWithoutBoundsIsSkipped() public {
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 3_000e8);
    }

    function test_whenAggregatorRevertsTheFeedItselfIsRead() public {
        proxy.setOwnBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        proxy.setAggregatorReverts();
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 0, "the proxy's own bounds applied");
    }

    function test_anEmptyAggregatorReturnIsIgnored() public {
        feed.setBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        proxy.setAggregatorEmpty();
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 3_000e8, "no revert, no bounds");
    }

    function test_anAggregatorWithNoCodeIsIgnored() public {
        proxy.setOwnBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        proxy.setAggregatorWord(uint256(uint160(makeAddr("not a contract"))));
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 0, "fell back to the proxy's own bounds");
    }

    function test_anAggregatorOfZeroIsIgnored() public {
        proxy.setOwnBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        proxy.setAggregatorWord(0);
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 0, "fell back to the proxy's own bounds");
    }

    function test_aDirtyAggregatorWordIsIgnored() public {
        feed.setBounds(int192(int256(3_000e8)), int192(int256(9_000e8)));
        proxy.setAggregatorWord((uint256(1) << 200) | uint256(uint160(address(feed))));
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 3_000e8, "the truncated address is not used");
    }

    function test_anEmptyBoundsReturnIsSkipped() public {
        RawBounds rb = new RawBounds();
        rb.setEmpty();
        proxy.setAggregatorWord(uint256(uint160(address(rb))));
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 3_000e8);
    }

    function test_anOutOfRangeBoundIsSkipped() public {
        RawBounds rb = new RawBounds();
        rb.set(uint256(1) << 200, 0);
        proxy.setAggregatorWord(uint256(uint160(address(rb))));
        (uint80 id, uint256 slot) = _round(3_000e8);
        assertEq(h.readPinned(id, slot), 3_000e8, "a min beyond int192 is not a bound");
        rb.set(uint256(int256(-1)), uint256(3_000e8));
        assertEq(h.readPinned(id, slot), 0, "a negative min is in range; the max still binds");
    }

    function test_aFullDrawAtTheAggregatorsMaximumCannotSettleAndEndsAtTheStallTimeout() public {
        BullsSettings.Params memory p = _params();
        p.priceFeed = address(proxy);
        g = _deploy(p);
        _start();
        for (uint256 i; i < 100; i++) _buy(i, 300_000);
        feed.setBounds(int192(int256(1_000e8)), int192(int256(3_000e8)));
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(3_000e8, vm.getBlockTimestamp());
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(rid);
        rid = feed.push(2_999e8, vm.getBlockTimestamp() + 1);
        vm.warp(vm.getBlockTimestamp() + 1);
        // The refused round was first at or after the slot, so the next one is not first either.
        vm.expectRevert(BullsTF.BadRound.selector);
        g.settleDraw(rid);
        // The draw cannot settle; 14 days after its slot it may be closed, which ends the season.
        vm.warp(slot + 14 days - 1);
        vm.expectRevert(BullsTF.StillSettleable.selector);
        g.closeStalledGame();
        vm.warp(slot + 14 days);
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _assertBooks();
    }
}
