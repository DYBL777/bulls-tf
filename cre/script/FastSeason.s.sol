// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {BullsTF} from "../../src/BullsTF.sol";
import {BullsSettings} from "../../script/BullsSettings.sol";
import {BullsKeeperReceiver} from "../contracts/BullsKeeperReceiver.sol";
import {TestUSDC} from "../contracts/TestUSDC.sol";

/**
 * @notice A fast season of the BullsETHtf demo on Base Sepolia, to test a CRE workflow against a
 *         real feed in days rather than months. TEST NETWORKS ONLY.
 *
 *         THE CLOCK RUNS 24 TIMES FASTER than the shipped game: a draw every 3 hours (not 72),
 *         picks closing 1 hour before each draw (not 24), a 14-hour stall (not 14 days) and
 *         sales stopping after 7 hours (not 7 days). The season is 6 draws, so about 18 hours;
 *         set TOTAL_DRAWS (4 to 156) for another length.
 *
 *         THE MONEY IS SMALL AND OPEN. The ticket is 1 test USDC, the minimum field is 34 (the
 *         smallest the tier shares allow) and one wallet may hold 34 tickets, so one wallet can
 *         fill a draw. The token is a TestUSDC anyone can mint.
 *
 *         FREE TICKETS follow the shipped rules in a season longer than their gate (11 draws
 *         played), and are off in a shorter one, the default 6 draws included.
 *
 *         THREE STEPS, each a forge script entry point.
 *
 *         DEPLOY. Deploys the token (or uses TEST_USDC), the game and the CRE receiver. Reads
 *         BENEFICIARY and FORWARDER (the CRE forwarder for Base Sepolia: the simulator's and the
 *         deployed network's differ).
 *
 *         START. Opens the first draw START_IN_HOURS (default 3, at least 3) from now. Reads GAME.
 *         Two hours is the game's own minimum, which a transaction mined a block later misses.
 *
 *         PLAY. Buys the field for the open draw from the sender's wallet, minting what it needs.
 *         Safe to run again: it tops up to TICKETS (default 34) and does nothing once picks have
 *         closed. Reads GAME and TEST_USDC (the token deploy printed).
 */
contract FastSeason is Script {
    uint256 internal constant DEFAULT_DRAWS = 6;
    uint256 internal constant MIN_FIELD = 34;
    uint256 internal constant TICKET = 1e6;

    /// @notice The demo's settings with the fast clock, the small ticket and the small field.
    function params(address beneficiary, address token, uint256 draws)
        public
        pure
        returns (BullsSettings.Params memory p)
    {
        p = BullsSettings.ethBaseSepoliaDemo(beneficiary);
        p.usdc = token;
        p.ticketPrice = TICKET;
        p.totalDraws = draws;
        p.minField = MIN_FIELD;
        p.maxPerWallet = MIN_FIELD;
        p.t = BullsTF.Timings({
            drawInterval: 3 hours,
            pickCutoff: 1 hours,
            minPickWindow: 1 hours,
            stallTimeout: 14 hours,
            buyHaltAfter: 7 hours
        });
        // The constructor refuses a gate at or past the season's length, so a season too short
        // for the shipped gate runs without free tickets.
        if (draws <= p.l.freeFrom) p.l = BullsTF.FreeRules({freeMax: 0, freeFrom: 0, freeStep: 0});
    }

    function deploy() external returns (BullsTF g, BullsKeeperReceiver receiver, address token) {
        require(block.chainid == 84532, "FastSeason: Base Sepolia only");
        address beneficiary = vm.envAddress("BENEFICIARY");
        address forwarder = vm.envAddress("FORWARDER");
        uint256 draws = vm.envOr("TOTAL_DRAWS", DEFAULT_DRAWS);
        token = vm.envOr("TEST_USDC", address(0));

        // The feed is fixed for the life of the contract, so check it is the one intended.
        AggregatorV3Interface feed = AggregatorV3Interface(BullsSettings.BASE_SEPOLIA_ETH_USD);
        require(keccak256(bytes(feed.description())) == keccak256(bytes("ETH / USD")), "FastSeason: wrong feed");
        require(feed.decimals() == 8, "FastSeason: feed decimals");

        vm.startBroadcast();
        if (token == address(0)) token = address(new TestUSDC());
        g = BullsSettings.deploy(params(beneficiary, token, draws));
        receiver = new BullsKeeperReceiver(g, forwarder);
        vm.stopBroadcast();

        console.log("Test USDC       ", token);
        console.log("Game            ", address(g));
        console.log("Receiver        ", address(receiver));
        console.log("Next: start() once the game and receiver are checked.");
    }

    function start() external {
        BullsTF g = BullsTF(vm.envAddress("GAME"));
        uint256 hrs = vm.envOr("START_IN_HOURS", uint256(3));
        require(hrs >= 3 && hrs <= 24 * 30, "FastSeason: START_IN_HOURS must be 3 or more");
        uint256 first = block.timestamp + hrs * 1 hours;
        vm.broadcast();
        g.startGame(first);
        console.log("First draw at", first);
    }

    function play() external {
        BullsTF g = BullsTF(vm.envAddress("GAME"));
        uint256 want = vm.envOr("TICKETS", MIN_FIELD);
        if (g.phase() != BullsTF.Phase.OPEN || block.timestamp >= g.picksCloseAt()) {
            console.log("Picks are closed for the open draw: nothing to buy");
            return;
        }

        vm.startBroadcast();
        (, address me, ) = vm.readCallers();
        (uint32 lastEpoch, uint32 held, , , , , , ) = g.players(me);
        uint256 have = lastEpoch == g.currentEpoch() ? held : 0;
        if (have >= want) {
            vm.stopBroadcast();
            console.log("Already holds tickets in this draw:", have);
            return;
        }
        uint256 n = want - have;

        TestUSDC token = TestUSDC(vm.envAddress("TEST_USDC"));
        token.mint(me, g.quoteTicket(me) * n);
        token.approve(address(g), type(uint256).max);

        // Predictions are spread a cent apart around the feed's latest answer.
        (, int256 answer, , , ) = g.PRICE_FEED().latestRoundData();
        uint256 centre = uint256(answer) / g.PRICE_STEP();
        uint256 low = centre > n / 2 ? centre - n / 2 : 1;
        for (uint256 i; i < n; i++) g.buyTicket(low + i);
        vm.stopBroadcast();
        console.log("Bought tickets:", n);
    }
}
