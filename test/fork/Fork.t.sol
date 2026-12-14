// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {BullsTF, IAggregatorBounds, IAggregatorProxy} from "../../src/BullsTF.sol";
import {BullsSettings} from "../../script/BullsSettings.sol";
import {BullsHarness} from "../Pinned.t.sol";
import {Deploy} from "../../script/Deploy.s.sol";
import {SeasonArcCopy} from "../../script/SeasonArcCopy.sol";

/**
 * @notice Against the real chains. Each test reads its RPC URL from the environment
 *         (BASE_RPC_URL, ARBITRUM_RPC_URL, BASE_SEPOLIA_RPC_URL) and is marked SKIPPED, not
 *         passed, when it is absent.
 *         Run with: FOUNDRY_PROFILE=fork forge test --match-path "test/fork/*"
 *
 *         What it checks: the shipped feed, sequencer and USDC addresses are what the settings
 *         say they are; the pinned read picks the first real round at or after a slot, using the
 *         feed's real round ids; the answer bounds come from the aggregator behind the proxy and a
 *         real answer sits inside them; tickets can be bought with real USDC; the deploy
 *         script's checks of the feed and sequencer pass when made through the node.
 */
contract ForkTest is Test {
    function _fork(string memory env) internal returns (bool) {
        string memory url = vm.envOr(env, string(""));
        if (bytes(url).length == 0) { vm.skip(true); return false; }
        vm.createSelectFork(url);
        return true;
    }

    function _checkChain(BullsSettings.Params memory p, string memory desc) internal {
        AggregatorV3Interface feed = AggregatorV3Interface(p.priceFeed);
        assertEq(feed.description(), desc, "feed");
        assertEq(feed.decimals(), 8, "feed decimals");
        if (p.sequencerFeed != address(0)) {
            (, int256 seqAnswer, uint256 startedAt, , ) = AggregatorV3Interface(p.sequencerFeed).latestRoundData();
            assertEq(seqAnswer, 0, "sequencer up");
            assertGt(startedAt, 0);
        }
        assertEq(IERC20Metadata(p.usdc).decimals(), 6, "usdc decimals");
        assertEq(IERC20Metadata(p.usdc).symbol(), "USDC", "usdc symbol");

        // SeasonArc first: the game's constructor refuses a chain where it has no code, and on a
        // chain without it, placing it is a call (so it comes before any prank).
        SeasonArcCopy.place();

        // The pinned read on real history. Take three consecutive rounds a, b, c in one phase
        // (this assumes the latest round is not one of the first two of a new phase) and a slot
        // one second after a: b is the first round at or after the slot.
        BullsHarness h = new BullsHarness(p);
        (uint80 c, , , , ) = feed.latestRoundData();
        uint80 b = c - 1;
        uint80 a = c - 2;
        (, int256 ansB, , uint256 atB, ) = feed.getRoundData(b);
        (, , , uint256 atA, ) = feed.getRoundData(a);
        if (atA == atB) {
            // Two rounds in one second: no slot separates them, so only this check is skipped.
            emit log("rounds a and b share a timestamp: pinned-read check skipped");
        } else {
            uint256 slot = atA + 1;
            assertEq(h.readPinned(b, slot), uint256(ansB), "the first round at or after the slot");
            assertEq(h.readPinned(a, slot), 0, "a round before the slot");
            assertEq(h.readPinned(c, slot), 0, "a later round");
        }

        // The answer bounds the pinned read applies, read where it reads them: on the aggregator
        // behind the proxy. Logged so a run shows the real figures; a recent real answer (round
        // b) must sit inside them.
        address agg = IAggregatorProxy(p.priceFeed).aggregator();
        assertGt(agg.code.length, 0, "aggregator behind the proxy");
        try IAggregatorBounds(agg).minAnswer() returns (int192 mn) {
            emit log_named_int("aggregator minAnswer", mn);
            assertGt(ansB, int256(mn), "a real answer above the minimum");
        } catch { emit log("aggregator has no minAnswer: check skipped"); }
        try IAggregatorBounds(agg).maxAnswer() returns (int192 mx) {
            emit log_named_int("aggregator maxAnswer", mx);
            if (mx > 0) assertLt(ansB, int256(mx), "a real answer below the maximum");
        } catch { emit log("aggregator has no maxAnswer: check skipped"); }

        // Real USDC through a real buy.
        address owner = makeAddr("owner");
        vm.prank(owner);
        BullsTF g = BullsSettings.deploy(p);
        vm.prank(owner);
        g.startGame(vm.getBlockTimestamp() + 3 days);
        address buyer = makeAddr("buyer");
        deal(p.usdc, buyer, 100e6);
        vm.startPrank(buyer);
        IERC20Metadata(p.usdc).approve(address(g), type(uint256).max);
        g.buyTicket(g.currentEpoch(), keccak256(abi.encode(buyer, uint256(ansB) / p.priceStep, bytes32(uint256(1)))), "", bytes32(0), "");
        vm.stopPrank();
        assertEq(IERC20Metadata(p.usdc).balanceOf(address(g)), 10e6);
        (, , bool ok) = g.solvency();
        assertTrue(ok);

        // The deploy script as it runs against a live chain: its feed and sequencer checks made
        // through the node (eth_call), its build check, the deployment, and its link check against
        // SeasonArc as the chain has it (Base Sepolia already holds the shipping copy; elsewhere
        // the deploy above placed it).
        vm.setEnv("BENEFICIARY", vm.toString(makeAddr("beneficiary")));
        BullsTF d = new Deploy().run();
        assertEq(address(d.PRICE_FEED()), p.priceFeed, "the script deployed the shipped feed");
    }

    function test_fork_base_BullsETHtf() public {
        if (!_fork("BASE_RPC_URL")) return;
        _checkChain(BullsSettings.ethBase(makeAddr("beneficiary")), "ETH / USD");
    }

    function test_fork_baseSepolia_demo() public {
        if (!_fork("BASE_SEPOLIA_RPC_URL")) return;
        _checkChain(BullsSettings.ethBaseSepoliaDemo(makeAddr("beneficiary")), "ETH / USD");
    }

    function test_fork_arbitrum_BullsBTCtf() public {
        if (!_fork("ARBITRUM_RPC_URL")) return;
        _checkChain(BullsSettings.btcArbitrum(makeAddr("beneficiary")), "BTC / USD");
    }
}
