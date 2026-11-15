// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {BullsKeeperReceiver} from "../cre/contracts/BullsKeeperReceiver.sol";
import {TestUSDC} from "../cre/contracts/TestUSDC.sol";
import {FastSeason} from "../cre/script/FastSeason.s.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/// @notice The fast Base Sepolia season: the settings the constructor accepts, a whole season
///         driven by CRE receiver reports on the 3-hour clock, and the three script steps.
contract FastSeasonTest is Base {
    FastSeason internal fs;
    BullsKeeperReceiver internal r;
    address internal fwd = makeAddr("forwarder");
    uint256 internal constant DRAWS = 6;
    uint256 internal constant HOUR = 1 hours;

    function setUp() public override {
        fs = new FastSeason();
        super.setUp();
        r = new BullsKeeperReceiver(g, fwd);
    }

    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = fs.params(beneficiary, address(usdc), DRAWS);
        p.priceFeed = address(feed);
        p.sequencerFeed = address(0);
    }

    function _send(BullsKeeperReceiver.Action a, uint256 arg) internal {
        vm.prank(fwd);
        r.onReport(new bytes(0), abi.encode(block.chainid, uint8(a), arg));
    }

    function _act() internal view returns (BullsKeeperReceiver.Action a) {
        (a, , , , ) = r.nextAction();
    }

    // ── The settings ──────────────────────────────────────────────────────────

    function test_theFastClockIsTheShippedClockOverTwentyFour() public view {
        assertEq(g.DRAW_INTERVAL(), 72 hours / 24);
        assertEq(g.PICK_CUTOFF(), 24 hours / 24);
        assertEq(g.STALL_TIMEOUT(), 14 days / 24);
        assertEq(g.BUY_HALT_AFTER(), 7 days / 24);
        assertEq(g.MIN_PICK_WINDOW(), 1 hours);
        assertEq(g.TICKET_PRICE(), 1e6);
        assertEq(g.MIN_FIELD(), 34);
        assertEq(g.MAX_TICKETS_PER_WALLET(), 34);
        assertEq(g.TOTAL_DRAWS(), DRAWS);
    }

    function test_theConstructorAcceptsEverySeasonLengthTheScriptAllows() public {
        uint256[7] memory lengths = [uint256(4), 5, 6, 8, 12, 30, 156];
        for (uint256 i; i < lengths.length; i++) {
            BullsSettings.Params memory p = _params();
            p.totalDraws = lengths[i];
            BullsTF d = BullsSettings.deploy(p);
            assertEq(d.TOTAL_DRAWS(), lengths[i]);
        }
    }

    function test_theSmallestFieldIsTheSmallestTheTierSharesAllow() public {
        BullsSettings.Params memory p = _params();
        p.minField = 33;
        vm.expectRevert(BullsTF.BadSetting.selector);
        BullsSettings.deploy(p);
    }

    function test_theTestTokenIsSixDecimalsAndOpenToMint() public {
        TestUSDC t = new TestUSDC();
        assertEq(t.decimals(), 6);
        vm.prank(makeAddr("anyone"));
        t.mint(makeAddr("someone"), 5e6);
        assertEq(t.balanceOf(makeAddr("someone")), 5e6);
    }

    // ── A whole fast season, on reports ───────────────────────────────────────

    function _startFast() internal returns (uint256 first) {
        first = vm.getBlockTimestamp() + 3 hours;
        vm.prank(owner);
        g.startGame(first);
    }

    function _fillOneWallet() internal {
        for (uint256 i; i < 34; i++) _buy(0, 300_000 - 17 + i);
    }

    function test_aFastSeasonRunsToTheEndOnTheThreeHourClock() public {
        uint256 first = _startFast();
        for (uint256 d = 1; d <= DRAWS; d++) {
            uint256 slot = first + (d - 1) * 3 hours;
            assertEq(_slot(), slot, "each draw is three hours after the one before");
            _fillOneWallet();
            vm.warp(slot);
            uint80 rid = feed.push(P0, vm.getBlockTimestamp());
            (BullsKeeperReceiver.Action a, , bool need, , ) = r.nextAction();
            assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.SETTLE));
            assertTrue(need);
            _send(BullsKeeperReceiver.Action.SETTLE, rid);
            while (_act() == BullsKeeperReceiver.Action.CONTINUE) _send(BullsKeeperReceiver.Action.CONTINUE, 0);
            while (_act() == BullsKeeperReceiver.Action.CREDIT) _send(BullsKeeperReceiver.Action.CREDIT, 0);
            (, BullsTF.Status st, , , , ) = g.epochInfo(d);
            assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED), "no draw was cancelled");
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        assertEq(vm.getBlockTimestamp(), first + (DRAWS - 1) * 3 hours, "about 18 hours for six draws");
        assertEq(uint8(_act()), uint8(BullsKeeperReceiver.Action.NONE));
        _assertBooks();
    }

    function test_aFastGameNobodyRunsCanBeClosedAfterFourteenHours() public {
        uint256 first = _startFast();
        _fillOneWallet();
        // A draw holding the minimum field is closable only once the stall has run from its slot.
        vm.warp(first + 14 hours - 1);
        vm.expectRevert(BullsTF.StillSettleable.selector);
        g.closeStalledGame();
        vm.warp(first + 14 hours);
        g.closeStalledGame();
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
    }

    // ── The script steps ──────────────────────────────────────────────────────

    function test_playBuysTheFieldOnceAndStopsWhenPicksClose() public {
        uint256 first = _startFast();
        vm.setEnv("GAME", vm.toString(address(g)));
        vm.setEnv("TEST_USDC", vm.toString(address(usdc)));
        vm.setEnv("TICKETS", "34");
        fs.play();
        assertEq(g.ticketCount(), 34);
        fs.play(); // already holds them
        assertEq(g.ticketCount(), 34);

        vm.warp(first - 1 hours);
        fs.play(); // picks have closed
        assertEq(g.ticketCount(), 34);
    }

    function test_playTopsUpToTheFieldAndSpreadsPredictionsAroundThePrice() public {
        _startFast();
        vm.setEnv("GAME", vm.toString(address(g)));
        vm.setEnv("TEST_USDC", vm.toString(address(usdc)));
        vm.setEnv("TICKETS", "10");
        fs.play();
        assertEq(g.ticketCount(), 10);
        vm.setEnv("TICKETS", "34");
        fs.play();
        assertEq(g.ticketCount(), 34);
        // Each run spreads its tickets a cent apart around the price: the first ten from 5 cents
        // under, the top-up of 24 from 12 cents under.
        (, , , , uint64 first10, ) = g.tickets(1);
        (, , , , uint64 last10, ) = g.tickets(10);
        (, , , , uint64 first24, ) = g.tickets(11);
        (, , , , uint64 last24, ) = g.tickets(34);
        assertEq(first10, 300_000 - 5);
        assertEq(last10, 300_000 - 5 + 9);
        assertEq(first24, 300_000 - 12);
        assertEq(last24, 300_000 - 12 + 23);
    }

    /// @dev In a test a script's broadcast comes from forge's default sender, so the game here is
    ///      deployed by that address, as a real deployment is owned by the key that broadcasts.
    ///      The settings are built first: building them is a call, and a prank covers one call.
    function test_startOpensTheFirstDrawAndRefusesLessThanThreeHours() public {
        BullsSettings.Params memory p = _params();
        vm.prank(0x1804c8AB1F12E6bbf3894d4083f33e07309d1f38);
        BullsTF d = BullsSettings.deploy(p);
        vm.setEnv("GAME", vm.toString(address(d)));

        vm.setEnv("START_IN_HOURS", "2");
        vm.expectRevert("FastSeason: START_IN_HOURS must be 3 or more");
        fs.start();

        vm.setEnv("START_IN_HOURS", "3");
        fs.start();
        assertEq(uint8(d.phase()), uint8(BullsTF.Phase.OPEN));
        (, , uint256 slot, , , ) = d.epochInfo(d.currentEpoch());
        assertEq(slot, vm.getBlockTimestamp() + 3 hours);
    }

    function test_deployMakesTheGameTheReceiverAndTheTokenOnBaseSepolia() public {
        vm.chainId(84532);
        address sepoliaFeed = BullsSettings.BASE_SEPOLIA_ETH_USD;
        vm.etch(sepoliaFeed, hex"00");
        vm.mockCall(sepoliaFeed, abi.encodeWithSelector(AggregatorV3Interface.description.selector), abi.encode("ETH / USD"));
        vm.mockCall(sepoliaFeed, abi.encodeWithSelector(AggregatorV3Interface.decimals.selector), abi.encode(uint8(8)));
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        vm.setEnv("FORWARDER", vm.toString(fwd));
        vm.setEnv("TOTAL_DRAWS", "8");
        vm.setEnv("TEST_USDC", vm.toString(address(0)));
        (BullsTF d, BullsKeeperReceiver rc, address token) = fs.deploy();
        assertEq(address(rc.GAME()), address(d));
        assertEq(rc.forwarder(), fwd);
        assertGt(token.code.length, 0);
        assertEq(address(d.PRICE_FEED()), sepoliaFeed);
        assertEq(d.SEQUENCER_FEED(), address(0));
        assertEq(d.TOTAL_DRAWS(), 8);
        assertEq(d.DRAW_INTERVAL(), 3 hours);
        assertEq(TestUSDC(token).decimals(), 6);
    }

    function test_deployRefusesOtherChainsAndTheWrongFeed() public {
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        vm.setEnv("FORWARDER", vm.toString(fwd));
        vm.chainId(8453);
        vm.expectRevert("FastSeason: Base Sepolia only");
        fs.deploy();

        vm.chainId(84532);
        address sepoliaFeed = BullsSettings.BASE_SEPOLIA_ETH_USD;
        vm.etch(sepoliaFeed, hex"00");
        vm.mockCall(sepoliaFeed, abi.encodeWithSelector(AggregatorV3Interface.description.selector), abi.encode("BTC / USD"));
        vm.mockCall(sepoliaFeed, abi.encodeWithSelector(AggregatorV3Interface.decimals.selector), abi.encode(uint8(8)));
        vm.expectRevert("FastSeason: wrong feed");
        fs.deploy();
    }
}
