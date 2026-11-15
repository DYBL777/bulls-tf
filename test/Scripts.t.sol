// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {Deploy} from "../script/Deploy.s.sol";
import {Settle} from "../script/Settle.s.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/// @notice The deploy script without its build and link checks. In a test, forge links the
///         library at an address of its own choosing rather than where a broadcast places it, and
///         the test build is not the clean build the script requires, so both checks are tested
///         on their own below.
contract DeployUnlinked is Deploy {
    function _checkLink(address) internal view override {}
    function _checkBuild() internal view override {}
    function checkLink(address game) external view { super._checkLink(game); }
    function checkBuild() external view { super._checkBuild(); }
}

/// @notice The deploy script deploys the shipped settings and checks the feed it is given; the
///         keeper script finds the right round, settles, and credits only what is due.
contract ScriptsTest is Base {
    /// @dev The shipped addresses hold no code in a test, and the game refuses an address with
    ///      none, so each gets a placeholder; the calls the deploy script makes are mocked.
    function setUp() public override {
        super.setUp();
        address[8] memory shipped = [
            BullsSettings.BASE_USDC, BullsSettings.BASE_ETH_USD, BullsSettings.BASE_SEQUENCER,
            BullsSettings.ARB_USDC, BullsSettings.ARB_BTC_USD, BullsSettings.ARB_SEQUENCER,
            BullsSettings.BASE_SEPOLIA_USDC, BullsSettings.BASE_SEPOLIA_ETH_USD
        ];
        for (uint256 i; i < shipped.length; i++) vm.etch(shipped[i], hex"00");
    }

    function _mockFeeds(address priceFeed, string memory desc, address sequencer) internal {
        vm.mockCall(priceFeed, abi.encodeWithSelector(AggregatorV3Interface.description.selector), abi.encode(desc));
        vm.mockCall(priceFeed, abi.encodeWithSelector(AggregatorV3Interface.decimals.selector), abi.encode(uint8(8)));
        vm.mockCall(sequencer, abi.encodeWithSelector(AggregatorV3Interface.latestRoundData.selector),
            abi.encode(uint80(1), int256(0), uint256(1), uint256(1), uint80(1)));
    }

    function test_deployOnBaseShipsBullsETHtf() public {
        vm.chainId(8453);
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        _mockFeeds(BullsSettings.BASE_ETH_USD, "ETH / USD", BullsSettings.BASE_SEQUENCER);
        BullsTF d = new DeployUnlinked().run();
        assertEq(address(d.PRICE_FEED()), BullsSettings.BASE_ETH_USD);
        assertEq(d.SEQUENCER_FEED(), BullsSettings.BASE_SEQUENCER);
        assertEq(d.PRICE_STEP(), 1e6);
        assertEq(d.TICKET_PRICE(), 10e6);
        assertEq(d.TOTAL_DRAWS(), 30);
        assertEq(d.MIN_FIELD(), 100);
        assertEq(d.MAX_FIELD(), 111_111);
        assertEq(d.DRAW_INTERVAL(), 72 hours);
        assertEq(d.BENEFICIARY(), beneficiary);
    }

    function test_deployOnArbitrumShipsBullsBTCtf() public {
        vm.chainId(42161);
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        _mockFeeds(BullsSettings.ARB_BTC_USD, "BTC / USD", BullsSettings.ARB_SEQUENCER);
        BullsTF d = new DeployUnlinked().run();
        assertEq(address(d.PRICE_FEED()), BullsSettings.ARB_BTC_USD);
        assertEq(d.PRICE_STEP(), 1e8);
    }

    function test_deployOnBaseSepoliaShipsTheDemo() public {
        vm.chainId(84532);
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        vm.mockCall(BullsSettings.BASE_SEPOLIA_ETH_USD,
            abi.encodeWithSelector(AggregatorV3Interface.description.selector), abi.encode("ETH / USD"));
        vm.mockCall(BullsSettings.BASE_SEPOLIA_ETH_USD,
            abi.encodeWithSelector(AggregatorV3Interface.decimals.selector), abi.encode(uint8(8)));
        BullsTF d = new DeployUnlinked().run();
        assertEq(address(d.PRICE_FEED()), BullsSettings.BASE_SEPOLIA_ETH_USD);
        assertEq(d.SEQUENCER_FEED(), address(0));
        assertEq(d.MIN_FIELD(), 50);
        assertEq(d.MAX_TICKETS_PER_WALLET(), 5);
        assertEq(d.TICKET_PRICE(), 10e6);
        assertEq(d.TOTAL_DRAWS(), 30);
    }

    function test_deployRefusesTheWrongFeedAndOtherChains() public {
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        vm.chainId(8453);
        _mockFeeds(BullsSettings.BASE_ETH_USD, "BTC / USD", BullsSettings.BASE_SEQUENCER);
        Deploy d = new DeployUnlinked();
        vm.expectRevert("Deploy: wrong feed");
        d.run();
        vm.chainId(1);
        vm.expectRevert("Deploy: no shipped settings for this chain");
        d.run();
    }

    function test_deployRefusesWrongDecimalsAndADownSequencer() public {
        vm.setEnv("BENEFICIARY", vm.toString(beneficiary));
        vm.chainId(8453);
        _mockFeeds(BullsSettings.BASE_ETH_USD, "ETH / USD", BullsSettings.BASE_SEQUENCER);
        vm.mockCall(BullsSettings.BASE_ETH_USD,
            abi.encodeWithSelector(AggregatorV3Interface.decimals.selector), abi.encode(uint8(18)));
        Deploy d = new DeployUnlinked();
        vm.expectRevert("Deploy: feed decimals");
        d.run();
        vm.mockCall(BullsSettings.BASE_ETH_USD,
            abi.encodeWithSelector(AggregatorV3Interface.decimals.selector), abi.encode(uint8(8)));
        vm.mockCall(BullsSettings.BASE_SEQUENCER, abi.encodeWithSelector(AggregatorV3Interface.latestRoundData.selector),
            abi.encode(uint80(1), int256(1), uint256(1), uint256(1), uint80(1)));
        vm.expectRevert("Deploy: sequencer reports down");
        d.run();
    }

    // ── SeasonArc's pin ──────────────────────────────────────────────────────

    /// @dev SeasonArc's runtime code from a build with the shipping settings, recorded once.
    function _shippedArc() internal view returns (bytes memory) {
        return vm.parseBytes(vm.readLine("./test/data/season-arc-runtime.txt"));
    }

    function _flip(bytes memory code, uint256 i) internal pure returns (bytes memory c) {
        c = bytes.concat(code);
        c[i] = bytes1(uint8(c[i]) ^ 0x01);
    }

    function test_theRecordedSeasonArcCarriesThePinnedInstructions() public {
        DeployUnlinked d = new DeployUnlinked();
        bytes memory code = _shippedArc();
        assertEq(code.length, 1_310);
        assertEq(d.instructionHash(code), d.SEASON_ARC_INSTRUCTIONS());
        // The whole code's hash, metadata included, as OPERATIONS gives it for this tree.
        assertEq(keccak256(code), 0x8e11285b4dbff25df6f5b201ef3f5ae194cf2c6bcbf9cd903db116dd7d7e89c7);
    }

    function test_thePinIgnoresTheMetadataTrailerButNotOneInstruction() public {
        DeployUnlinked d = new DeployUnlinked();
        bytes memory code = _shippedArc();
        uint256 n = code.length;
        // A byte inside the trailer (it holds the source's metadata hash): same instructions.
        bytes memory otherTrailer = _flip(code, n - 10);
        assertTrue(keccak256(otherTrailer) != keccak256(code));
        assertEq(d.instructionHash(otherTrailer), d.SEASON_ARC_INSTRUCTIONS());
        // One instruction byte: refused.
        assertTrue(d.instructionHash(_flip(code, 100)) != d.SEASON_ARC_INSTRUCTIONS());
        // Code too short to carry a length, or whose length field does not fit, hashes whole.
        assertEq(d.instructionHash(hex"00"), keccak256(hex"00"));
        assertEq(d.instructionHash(hex"00ff"), keccak256(hex"00ff"));
    }

    function test_theLinkCheckFindsALinkAndRefusesAMissingOrWrongOne() public {
        DeployUnlinked d = new DeployUnlinked();
        address a = address(0x1234567890AbcdEF1234567890aBcdef12345678);
        bytes memory code = abi.encodePacked(hex"6080", a, hex"00");
        assertTrue(d.links(code, a));
        assertFalse(d.links(code, address(0xdead)));

        // Some forge versions place the library at this address during a test and some do not,
        // so the test sets the address up itself for each case.
        address arc = d.seasonArcAddress();
        address game = address(0x6A3E);
        bytes memory shipped = _shippedArc();

        vm.etch(arc, "");
        vm.expectRevert("Deploy: SeasonArc is not where this build places it");
        d.checkLink(game);

        vm.etch(arc, _flip(shipped, 100));
        vm.expectRevert("Deploy: SeasonArc's code is not the shipping build");
        d.checkLink(game);

        vm.etch(arc, shipped);
        vm.etch(game, hex"6080");
        vm.expectRevert("Deploy: the game is not linked to this build's SeasonArc");
        d.checkLink(game);

        vm.etch(game, abi.encodePacked(hex"6080", arc, hex"00"));
        d.checkLink(game);
        // A copy that differs only in its metadata trailer passes.
        vm.etch(arc, _flip(shipped, shipped.length - 10));
        d.checkLink(game);
    }

    /// @dev Under the shipping settings the build carries the pin, and deploying it puts the same
    ///      code on chain; under the test profile (optimizer off) the build differs and the script
    ///      refuses it before sending anything. Other profiles change the compiler settings for
    ///      their own purposes and skip.
    function test_theDeployAcceptsTheShippingBuildOfSeasonArcAndRefusesAnother() public {
        DeployUnlinked d = new DeployUnlinked();
        string memory profile = vm.envOr("FOUNDRY_PROFILE", string("default"));
        if (keccak256(bytes(profile)) == keccak256("default")) {
            assertEq(d.seasonArcInstructions(), d.SEASON_ARC_INSTRUCTIONS());
            d.checkBuild();
            // With forge's own remappings off, the whole build is the same on any machine: the
            // recorded copy, trailer included, at the address OPERATIONS gives.
            assertEq(vm.getDeployedCode("SeasonArc.sol:SeasonArc"), _shippedArc(), "the recorded copy");
            assertEq(d.seasonArcAddress(), 0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1);
            bytes memory init = vm.getCode("SeasonArc.sol:SeasonArc");
            address placed;
            assembly ("memory-safe") { placed := create(0, add(init, 32), mload(init)) }
            assertEq(placed.code, vm.getDeployedCode("SeasonArc.sol:SeasonArc"), "on chain as compiled");
            assertEq(d.instructionHash(placed.code), d.SEASON_ARC_INSTRUCTIONS());
        } else if (keccak256(bytes(profile)) == keccak256("test")) {
            assertTrue(d.seasonArcInstructions() != d.SEASON_ARC_INSTRUCTIONS(), "optimizer off");
            vm.expectRevert("Deploy: SeasonArc's instructions are not the pinned ones; build with the shipping settings");
            d.checkBuild();
        } else {
            vm.skip(true);
        }
    }

    /// @dev A feed upgrade between slot and settlement: the search finds the new phase's first
    ///      round, which is refused; the round chosen by hand settles.
    function test_theKeeperSettlesWithAHandPickedRound() public {
        vm.setEnv("GAME", vm.toString(address(g)));
        Settle s = new Settle();
        _start();
        for (uint256 i; i < 100; i++) _buy(i, 299_950 + i);
        uint256 slot = _slot();
        uint80 first = feed.push(P0, slot + 5 minutes);
        feed.newPhase();
        uint80 found = feed.push(P0, slot + 2 hours);
        vm.warp(slot + 3 hours);
        assertEq(s.firstRoundAtOrAfter(AggregatorV3Interface(address(feed)), slot), found);
        vm.expectRevert(BullsTF.BadRound.selector);
        s.settle();
        s.settleWith(first);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
    }

    function test_theKeeperFindsTheFirstRoundAtOrAfterTheSlot() public {
        Settle s = new Settle();
        uint256 slot = vm.getBlockTimestamp() + 1_000;
        feed.push(1, slot - 5);
        uint80 first = feed.push(2, slot);
        feed.push(3, slot + 9);
        assertEq(s.firstRoundAtOrAfter(AggregatorV3Interface(address(feed)), slot), first);
        // Across a phase change the first round of the new phase is the answer.
        feed.newPhase();
        uint80 p2 = feed.push(4, slot + 20_000);
        assertEq(s.firstRoundAtOrAfter(AggregatorV3Interface(address(feed)), slot + 10_000), p2);
        assertEq(s.firstRoundAtOrAfter(AggregatorV3Interface(address(feed)), slot + 30_000), 0);
    }

    function test_theKeeperSettlesAndCreditsOnlyWhatIsDue() public {
        vm.setEnv("GAME", vm.toString(address(g)));
        Settle s = new Settle();
        _start();
        for (uint256 i; i < 150; i++) _buy(i, 299_900 + i);
        s.settle();                              // before the slot: nothing
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN));
        vm.warp(_slot());
        feed.push(P0, vm.getBlockTimestamp());
        s.settle();
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        s.credit(1, 150);
        uint256 credited;
        for (uint256 id = 1; id <= 150; id++) { (, , , bool done, , ) = g.tickets(id); if (done) credited++; }
        assertEq(credited, 15, "the fifteen winners, and no losing ticket");
        assertEq(g.prizesOwed(), 0);
        // An under-filled draw is cancelled with no round, and its refunds are credited.
        for (uint256 i; i < 20; i++) _buy(i, 300_000);
        vm.warp(_slot());
        s.settle();
        s.credit(151, 170);
        assertEq(g.refundsOwed(), 0);
    }

    function test_theKeeperDoesNothingBeforeTheStartOrAfterTheEnd() public {
        vm.setEnv("GAME", vm.toString(address(g)));
        Settle s = new Settle();
        s.settle();
        s.settleWith(1);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.PREGAME));
        _start();
        for (uint256 d = 1; d <= 30; d++) {
            for (uint256 i; i < 100; i++) _buy(i, 300_000 + i);
            _settleAt(P0);
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        s.settle();
        s.settleWith(1);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
    }
}
