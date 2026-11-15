// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {MockFeed} from "./Mocks.sol";

/// @notice The named variants in VARIANTS.md: each deploys with its own settings and settles a
///         draw at a price of its own size, on mocks. Real feeds, USDC and sequencer feeds are
///         the fork tests' job (test/fork), for the deployments that have addresses.
contract VariantsTest is Base {
    uint256 internal constant FIELD = 120;

    function test_everyVariantDeploysAndSettlesADrawAtItsOwnPriceSize() public {
        BullsSettings.Variant[] memory vs = BullsSettings.variants();
        for (uint256 i; i < vs.length; i++) {
            uint256 snap = vm.snapshotState();
            _run(vs[i]);
            vm.revertToState(snap);
        }
    }

    function _run(BullsSettings.Variant memory v) internal {
        feed = new MockFeed(v.feed);
        feed.push(v.samplePrice, vm.getBlockTimestamp());
        BullsSettings.Params memory p = BullsSettings.variant(v, beneficiary);
        p.usdc = address(usdc);
        p.priceFeed = address(feed);
        p.sequencerFeed = address(seq);
        g = _deploy(p);
        assertEq(g.PRICE_STEP(), v.priceStep, v.name);
        assertEq(g.MAX_PREDICTION(), v.maxPrediction, v.name);
        assertEq(g.DRAW_INTERVAL(), _interval(v.pace), v.name);

        _start();
        // A field spread one step apart either side of the price, so the walk runs at this
        // variant's scale; the ticket on the price itself must win tier one.
        uint256 at = uint256(v.samplePrice) / v.priceStep;
        assertGt(at, FIELD / 2, v.name);
        assertLe(at + FIELD / 2, v.maxPrediction, v.name);
        uint256 exact;
        for (uint256 k; k < FIELD; k++) {
            uint256 id = _buy(k, at + k - FIELD / 2);
            if (k == FIELD / 2) exact = id;
        }
        _settleAt(v.samplePrice);
        assertEq(g.currentEpoch(), 2, v.name);
        (uint256 tier, uint256 prize) = g.tierOf(exact);
        assertEq(tier, 0, v.name);
        assertGt(prize, 0, v.name);
        _assertBooks();
    }

    function _interval(BullsSettings.Pace pace) internal pure returns (uint256) {
        if (pace == BullsSettings.Pace.Weekly) return 7 days;
        if (pace == BullsSettings.Pace.Hourly) return 1 hours;
        if (pace == BullsSettings.Pace.ThreeHourly) return 3 hours;
        return 72 hours;
    }

    /// @dev An agent variant runs back to back: every draw settles at its slot and the next
    ///      opens one interval later, through a whole hourly season of 156 draws.
    function test_anHourlyAgentSeasonRunsAllItsDraws() public {
        BullsSettings.Variant[] memory vs = BullsSettings.variants();
        BullsSettings.Variant memory v = vs[10];
        assertEq(uint8(v.pace), uint8(BullsSettings.Pace.Hourly));
        feed = new MockFeed(v.feed);
        feed.push(v.samplePrice, vm.getBlockTimestamp());
        BullsSettings.Params memory p = BullsSettings.variant(v, beneficiary);
        p.usdc = address(usdc);
        p.priceFeed = address(feed);
        p.sequencerFeed = address(seq);
        g = _deploy(p);
        assertEq(g.TICKET_PRICE(), 1e6);
        _start();
        uint256 at = uint256(v.samplePrice) / v.priceStep;
        uint256 lastSlot;
        for (uint256 d = 1; d <= 156; d++) {
            uint256 slot = _slot();
            if (d > 1) assertEq(slot, lastSlot + 1 hours, "back to back");
            lastSlot = slot;
            for (uint256 k; k < 100; k++) _buy(k, at + k);
            _settleAt(v.samplePrice);
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _assertBooks();
    }

    /// @dev The two variants with addresses must match their full settings, so the table and
    ///      the deployments cannot drift apart.
    function test_theEthAndBtcVariantsMatchTheirDeploymentSettings() public pure {
        BullsSettings.Variant[] memory vs = BullsSettings.variants();
        _same(BullsSettings.variant(vs[0], address(1)), BullsSettings.ethBase(address(1)));
        _same(BullsSettings.variant(vs[1], address(1)), BullsSettings.btcArbitrum(address(1)));
    }

    function _same(BullsSettings.Params memory a, BullsSettings.Params memory b) internal pure {
        a.usdc = b.usdc;
        a.priceFeed = b.priceFeed;
        a.sequencerFeed = b.sequencerFeed;
        assertEq(keccak256(abi.encode(a)), keccak256(abi.encode(b)));
    }

    /// @dev Every variant in the table is named in VARIANTS.md, and the file names no other.
    function test_variantsMdNamesEveryVariant() public view {
        string memory md = vm.readFile("VARIANTS.md");
        BullsSettings.Variant[] memory vs = BullsSettings.variants();
        for (uint256 i; i < vs.length; i++) {
            assertTrue(vm.contains(md, string.concat("| ", vs[i].name, " |")), vs[i].name);
        }
        // One table row per variant: count the rows that start with "| Bulls".
        assertEq(vm.split(md, "\n| Bulls").length - 1, vs.length, "rows in VARIANTS.md");
    }
}
