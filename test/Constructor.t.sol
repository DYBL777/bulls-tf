// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {SeasonArc} from "season-arc/SeasonArc.sol";

/// @notice Every constructor bound refuses one step past its edge and accepts the edge itself,
///         and every shipped setting deploys, the demo's included.
contract ConstructorTest is Base {
    function _refused(BullsSettings.Params memory p, bytes4 err) internal {
        vm.expectRevert(err);
        BullsSettings.deploy(p);
    }

    function test_theShippedSettingsDeploy() public {
        BullsSettings.Params memory eth = BullsSettings.ethBase(beneficiary);
        eth.usdc = address(usdc); eth.priceFeed = address(feed); eth.sequencerFeed = address(seq);
        BullsTF a = BullsSettings.deploy(eth);
        assertEq(a.PRICE_STEP(), 1e6);
        BullsSettings.Params memory btc = BullsSettings.btcArbitrum(beneficiary);
        btc.usdc = address(usdc); btc.priceFeed = address(feed); btc.sequencerFeed = address(seq);
        BullsTF b = BullsSettings.deploy(btc);
        assertEq(b.PRICE_STEP(), 1e8);
        BullsSettings.Params memory demo = BullsSettings.ethBaseSepoliaDemo(beneficiary);
        demo.usdc = address(usdc); demo.priceFeed = address(feed);
        BullsTF dm = BullsSettings.deploy(demo);
        assertEq(dm.MIN_FIELD(), 50);
        uint256[3] memory c = a.winnerCounts(10_000);
        assertEq(c[0], 100); assertEq(c[1], 300); assertEq(c[2], 600);
        c = a.winnerCounts(100);
        assertEq(c[0], 1); assertEq(c[1], 3); assertEq(c[2], 6);
        c = a.winnerCounts(111_111);
        assertEq(c[0], 1_111); assertEq(c[1], 3_333); assertEq(c[2], 6_667);
        // Below the shipped minimum fields, but allowed by a lower one: at 20 tickets every tier
        // has its one winner only through the floor.
        c = a.winnerCounts(20);
        assertEq(c[0], 1); assertEq(c[1], 1); assertEq(c[2], 1);
    }

    function test_addresses() public {
        BullsSettings.Params memory p = _params();
        p.usdc = address(0); _refused(p, BullsTF.InvalidAddress.selector);
        p = _params(); p.priceFeed = address(0); _refused(p, BullsTF.InvalidAddress.selector);
        p = _params(); p.beneficiary = address(0); _refused(p, BullsTF.InvalidAddress.selector);
        p = _params(); p.beneficiary = address(usdc); _refused(p, BullsTF.InvalidAddress.selector);
        p = _params(); p.beneficiary = address(feed); _refused(p, BullsTF.InvalidAddress.selector);
        p = _params(); p.beneficiary = vm.computeCreateAddress(address(this), vm.getNonce(address(this)));
        _refused(p, BullsTF.InvalidAddress.selector);
    }

    function test_everyCalledAddressMustHoldCode() public {
        bytes4 E = BullsTF.InvalidAddress.selector;
        BullsSettings.Params memory p;
        p = _params(); p.usdc = makeAddr("no token"); _refused(p, E);
        p = _params(); p.priceFeed = makeAddr("no feed"); _refused(p, E);
        p = _params(); p.sequencerFeed = makeAddr("no sequencer"); _refused(p, E);
        p = _params(); p.sequencerFeed = address(0);
        assertEq(BullsSettings.deploy(p).SEQUENCER_FEED(), address(0), "no sequencer feed is allowed");
        // The linked SeasonArc emptied: a game linked to an address with no code is refused.
        // Built directly, as BullsSettings.deploy would try to place SeasonArc again.
        vm.etch(address(SeasonArc), "");
        p = _params();
        vm.expectRevert(E);
        new BullsTF(
            p.usdc, p.priceFeed, p.sequencerFeed, p.beneficiary, p.ticketPrice, p.totalDraws,
            p.openingBps, p.maxField, p.minField, p.maxPerWallet, p.priceStep, p.maxPrediction,
            p.t, p.e, p.l
        );
    }

    function test_numericBounds() public {
        bytes4 E = BullsTF.BadSetting.selector;
        BullsSettings.Params memory p;
        p = _params(); p.ticketPrice = 0; _refused(p, E);
        p = _params(); p.ticketPrice = type(uint64).max / 3 + 1; _refused(p, E);
        p = _params(); p.totalDraws = 3; _refused(p, E);
        p = _params(); p.totalDraws = 157; _refused(p, E);
        p = _params(); p.openingBps = 999; _refused(p, E);
        p = _params(); p.openingBps = 5_001; _refused(p, E);
        p = _params(); p.maxField = 0; _refused(p, E);
        p = _params(); p.maxField = 1_111_111; _refused(p, E);
        p = _params(); p.minField = 0; _refused(p, E);
        p = _params(); p.minField = p.maxField + 1; _refused(p, E);
        p = _params(); p.maxPerWallet = 0; _refused(p, E);
        p = _params(); p.maxPerWallet = p.maxField + 1; _refused(p, E);
        p = _params(); p.priceStep = 0; _refused(p, E);
        p = _params(); p.priceStep = 1e30 + 1; _refused(p, E);
        p = _params(); p.maxPrediction = 0; _refused(p, E);
        p = _params(); p.maxPrediction = 2 ** 28 + 1; _refused(p, E);

        p = _params(); p.ticketPrice = type(uint64).max / 3; p.totalDraws = 4; p.openingBps = 1_000;
        p.maxField = 1_111_110; p.priceStep = 1e30; p.maxPrediction = 2 ** 28;
        p.l.freeFrom = 3;
        BullsSettings.deploy(p);
        p = _params(); p.totalDraws = 156; p.openingBps = 5_000; BullsSettings.deploy(p);
        p = _params(); p.ticketPrice = 1; p.minField = p.maxField; p.maxPerWallet = p.maxField;
        BullsSettings.deploy(p);
        p = _params(); p.priceStep = 1; p.maxPrediction = 1; BullsSettings.deploy(p);
    }

    function test_economicBounds() public {
        bytes4 E = BullsTF.BadSetting.selector;
        BullsSettings.Params memory p;
        p = _params(); p.e.treasuryBps = 2_001; _refused(p, E);
        p = _params(); p.e.reseedBps = 4_001; _refused(p, E);
        // The reseed cap on its own: with small tier shares the sum check would pass.
        p = _params(); p.e.t1PrizeBps = 1_000; p.e.t2PrizeBps = 1_000; p.e.reseedBps = 4_001; _refused(p, E);
        p = _params(); p.e.t1PrizeBps = 0; _refused(p, E);
        p = _params(); p.e.t2PrizeBps = 0; _refused(p, E);
        // tier one + tier two + reseed = BPS
        p = _params(); p.e.t1PrizeBps = 5_000; p.e.t2PrizeBps = 4_000; _refused(p, E);
        p = _params(); p.e.t1WinBps = 0; _refused(p, E);
        p = _params(); p.e.t2WinBps = 0; _refused(p, E);
        p = _params(); p.e.t3WinBps = 0; _refused(p, E);
        p = _params(); p.e.t3WinBps = 2_101; _refused(p, E);  // sum 2,501, over a quarter
        p = _params(); p.minField = 33; _refused(p, E);  // 33 x 300 < BPS
        p = _params(); p.e.t3WinBps = 99; p.minField = 101; _refused(p, E);  // 101 x 99 < BPS

        p = _params(); p.e.treasuryBps = 2_000; p.e.reseedBps = 4_000; p.e.t1PrizeBps = 3_000;
        p.e.t2PrizeBps = 2_999;
        p.minField = 34;
        BullsSettings.deploy(p);
        // Winners at exactly a quarter of the field.
        p = _params(); p.e.t3WinBps = 2_100; BullsSettings.deploy(p);
        // The lower edges, and a tier-three share of exactly one ticket at the minimum field.
        p = _params(); p.e.t3WinBps = 100;
        BullsSettings.deploy(p);
        p = _params(); p.e.t1PrizeBps = 1; p.e.t2PrizeBps = 1; p.e.t1WinBps = 1; BullsSettings.deploy(p);
    }

    function test_timingBounds() public {
        bytes4 E = BullsTF.BadSetting.selector;
        BullsSettings.Params memory p;
        p = _params(); p.t.drawInterval = 0; _refused(p, E);
        p = _params(); p.t.pickCutoff = 0; _refused(p, E);
        p = _params(); p.t.minPickWindow = 0; _refused(p, E);
        p = _params(); p.t.stallTimeout = 0; _refused(p, E);
        p = _params(); p.t.buyHaltAfter = 0; _refused(p, E);
        p = _params(); p.t.pickCutoff = 47 hours; _refused(p, E);  // + window + wait = interval
        p = _params(); p.t.stallTimeout = 9 days; _refused(p, E);  // three intervals
        p = _params(); p.t.buyHaltAfter = 96 hours - 1; _refused(p, E);  // interval + window
        p = _params(); p.t.buyHaltAfter = 14 days; _refused(p, E);
        p = _params(); p.t.revealGrace = 0; _refused(p, E);
        p = _params(); p.t.revealGrace = 24 hours; _refused(p, E);  // cutoff + window + wait = interval

        p = _params(); p.t.pickCutoff = 47 hours - 1; p.t.stallTimeout = 9 days + 1;
        p.t.buyHaltAfter = 96 hours;
        BullsSettings.deploy(p);
        p = _params(); p.t.buyHaltAfter = p.t.stallTimeout - 1; BullsSettings.deploy(p);
        p = _params(); p.t.pickCutoff = 1; p.t.minPickWindow = 1; BullsSettings.deploy(p);
        p = _params(); p.t.revealGrace = 24 hours - 1; BullsSettings.deploy(p);
        p = _params(); p.t.pickCutoff = 1; p.t.minPickWindow = 1; p.t.revealGrace = 72 hours - 3;
        BullsSettings.deploy(p);
    }
}
