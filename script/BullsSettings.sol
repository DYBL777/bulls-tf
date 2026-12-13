// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BullsTF} from "../src/BullsTF.sol";
import {SeasonArcCopy} from "./SeasonArcCopy.sol";

/**
 * @notice The shipped deployment settings, in one place. The deploy script reads them and the
 *         test suite reads them, so the settings the tests pass on are the settings that ship.
 *
 *         BullsETHtf: ETH/USD on Base, predictions in cents.
 *         BullsBTCtf: BTC/USD on Arbitrum One, predictions in whole dollars.
 *         BullsETHtf demo: ETH/USD on Base Sepolia, a test network, sized for a small group.
 *
 *         Every feed here reports 8 decimals, so one cent is 1e6 feed units and one dollar is 1e8.
 */
library BullsSettings {
    struct Params {
        address usdc;
        address priceFeed;
        address sequencerFeed;
        address beneficiary;
        uint256 ticketPrice;
        uint256 totalDraws;
        uint256 openingBps;
        uint256 maxField;
        uint256 minField;
        uint256 maxPerWallet;
        uint256 priceStep;
        uint256 maxPrediction;
        BullsTF.Timings t;
        BullsTF.Economics e;
        BullsTF.FreeRules l;    // free tickets for wallets that keep playing
    }

    // Base mainnet
    address internal constant BASE_USDC = 0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913;
    address internal constant BASE_ETH_USD = 0x71041dddad3595F9CEd3DcCFBe3D1F4b0a16Bb70;
    address internal constant BASE_SEQUENCER = 0xBCF85224fc0756B9Fa45aA7892530B47e10b6433;
    // Arbitrum One
    address internal constant ARB_USDC = 0xaf88d065e77c8cC2239327C5EDb3A432268e5831;
    address internal constant ARB_BTC_USD = 0x6ce185860a4963106506C203335A2910413708e9;
    address internal constant ARB_SEQUENCER = 0xFdB631F5EE196F0ed6FAa767959853A9F217697D;
    // Base Sepolia (test network). The USDC is Circle's test USDC: this game holds USDC itself and
    // uses no lending pool, so it needs no lender's test token. Chainlink lists no sequencer
    // uptime feed here.
    address internal constant BASE_SEPOLIA_USDC = 0x036CbD53842c5426634e7929541eC2318f3dCF7e;
    address internal constant BASE_SEPOLIA_ETH_USD = 0x4aDC67696bA383F43DD60A9e78F2C97Fbbfc7cb1;

    /// @notice The settings every deployment starts from; the demo overrides two of them (and
    ///         has no sequencer feed). Addresses are left zero.
    function shared() internal pure returns (Params memory p) {
        p.ticketPrice = 10e6;          // $10
        p.totalDraws = 30;
        p.openingBps = 5_000;          // draw one is sized to 50% of the pot
        p.maxField = 111_111;
        p.minField = 100;
        p.maxPerWallet = 1;
        p.t = BullsTF.Timings({
            drawInterval: 72 hours,
            pickCutoff: 24 hours,
            minPickWindow: 24 hours,
            stallTimeout: 14 days,
            buyHaltAfter: 7 days,
            revealGrace: 1 hours
        });
        p.e = BullsTF.Economics({
            treasuryBps: 2_000,        // 20% of every ticket
            reseedBps: 1_000,          // 10% of every draw but the last returns to the pot
            t1PrizeBps: 3_600,         // draws but the last: T1 36%, T2 32%, T3 the rest, 22%
            t2PrizeBps: 3_200,
            t1WinBps: 100,             // winners: the closest 1%, the next 3%, the next 6%
            t2WinBps: 300,
            t3WinBps: 600
        });
        p.l = BullsTF.FreeRules({
            freeMax: 20,               // free tickets in a draw, at most ...
            freeFrom: 11,              // ... for a wallet that has played 11 draws ...
            freeStep: 0                // ... up to its usual buy
                                       // (one, at one ticket a wallet, so the 20 does not bind)
        });
    }

    /// @notice BullsETHtf: ETH/USD on Base, one-cent steps, predictions up to $1,000,000.
    function ethBase(address beneficiary) internal pure returns (Params memory p) {
        p = shared();
        p.usdc = BASE_USDC;
        p.priceFeed = BASE_ETH_USD;
        p.sequencerFeed = BASE_SEQUENCER;
        p.beneficiary = beneficiary;
        p.priceStep = 1e6;
        p.maxPrediction = 100_000_000;
    }

    /// @notice BullsBTCtf: BTC/USD on Arbitrum One, one-dollar steps, predictions up to
    ///         $100,000,000.
    function btcArbitrum(address beneficiary) internal pure returns (Params memory p) {
        p = shared();
        p.usdc = ARB_USDC;
        p.priceFeed = ARB_BTC_USD;
        p.sequencerFeed = ARB_SEQUENCER;
        p.beneficiary = beneficiary;
        p.priceStep = 1e8;
        p.maxPrediction = 100_000_000;
    }

    /**
     * @notice BullsETHtf demo: ETH/USD on Base Sepolia, for a small group of testers. The money
     *         rules are BullsETHtf's; three settings differ.
     *
     *         MINIMUM FIELD 50, NOT 100. A demo with a few testers would otherwise see every draw
     *         cancelled and refunded until a stall close ends the game. The cost: winner
     *         counts are whole numbers, and in a small field a tier can take more than its share.
     *         From 50 to 1,000 tickets no field size puts draw one's tier-three prize under the
     *         $10 ticket; the lowest is $12.32, at 70 tickets (ECONOMICS.md, "Demo settings").
     *         The constructor's floor is 34 at these tier shares.
     *
     *         FIVE TICKETS PER WALLET, NOT ONE. Ten testers can fill a draw. A wallet may hold
     *         five predictions in one draw, so it covers more of the price range than a one-ticket
     *         wallet; the free-ticket gate still counts draws played, not tickets.
     *
     *         NO SEQUENCER FEED. Chainlink lists none for Base Sepolia, so the sequencer check is
     *         off; the price feed is still read the same way.
     */
    function ethBaseSepoliaDemo(address beneficiary) internal pure returns (Params memory p) {
        p = shared();
        p.usdc = BASE_SEPOLIA_USDC;
        p.priceFeed = BASE_SEPOLIA_ETH_USD;
        p.sequencerFeed = address(0);
        p.beneficiary = beneficiary;
        p.priceStep = 1e6;
        p.maxPrediction = 100_000_000;
        p.minField = 50;
        p.maxPerWallet = 5;
    }

    /**
     * @notice A named variant: the same contract on another asset, with the price step, range
     *         and draw timing that asset needs. VARIANTS.md lists them; the tests deploy each
     *         one on mocks and settle a draw at `samplePrice`.
     *
     *         ADDRESSES ARE NOT HERE. A variant's feed, USDC and sequencer feed are taken from
     *         Chainlink's and Circle's directories for the chain it is deployed on. Only BullsETHtf
     *         on Base and BullsBTCtf on Arbitrum One have their addresses above, and only they and
     *         the Base Sepolia demo have a path in script/Deploy.s.sol, which refuses a feed that
     *         does not report 8 decimals; a variant needs a deploy entry of its own with the same
     *         checks.
     */
    struct Variant {
        string name;
        string feed;            // the Chainlink feed's name
        uint256 priceStep;      // feed units (8 decimals: 1e6 is one cent, 1e8 one dollar)
        uint256 maxPrediction;
        Pace pace;
        int256 samplePrice;     // a price of the right size for the tests, not a forecast
    }

    /// @notice How often a variant draws. Standard is the shipped 72 hours. Weekly is for markets
    ///         that close (gold, stocks). Hourly and ThreeHourly are for automated players
    ///         (agents): a $1 ticket, 156 draws, up to ten tickets a wallet, and a field small
    ///         enough to credit before the next draw (1,500 hourly, 4,500 three-hourly).
    enum Pace { Standard, Weekly, Hourly, ThreeHourly }

    function variants() internal pure returns (Variant[] memory v) {
        v = new Variant[](12);
        v[0] = Variant("BullsETHtf", "ETH / USD", 1e6, 100_000_000, Pace.Standard, 3_000e8);
        v[1] = Variant("BullsBTCtf", "BTC / USD", 1e8, 100_000_000, Pace.Standard, 100_000e8);
        v[2] = Variant("BullsBNBtf", "BNB / USD", 1e6, 100_000_000, Pace.Standard, 900e8);
        v[3] = Variant("BullsSOLtf", "SOL / USD", 1e6, 100_000_000, Pace.Standard, 180e8);
        v[4] = Variant("BullsGOLDtf", "XAU / USD", 1e6, 100_000_000, Pace.Weekly, 4_000e8);
        v[5] = Variant("BullsNVDAtf", "NVDA / USD", 1e6, 100_000_000, Pace.Weekly, 180e8);
        v[6] = Variant("BullsTSLAtf", "TSLA / USD", 1e6, 100_000_000, Pace.Weekly, 400e8);
        v[7] = Variant("BullsAAPLtf", "AAPL / USD", 1e6, 100_000_000, Pace.Weekly, 230e8);
        v[8] = Variant("BullsSPYtf", "SPY / USD", 1e6, 100_000_000, Pace.Weekly, 600e8);
        v[9] = Variant("BullsQQQtf", "QQQ / USD", 1e6, 100_000_000, Pace.Weekly, 500e8);
        v[10] = Variant("BullsETHtf-1h", "ETH / USD", 1e6, 100_000_000, Pace.Hourly, 3_000e8);
        v[11] = Variant("BullsETHtf-3h", "ETH / USD", 1e6, 100_000_000, Pace.ThreeHourly, 3_000e8);
    }

    /// @notice A variant's settings: the shared money rules, its price step and range, and its
    ///         pace's timings. Addresses are left zero.
    function variant(Variant memory v, address beneficiary) internal pure returns (Params memory p) {
        p = shared();
        p.beneficiary = beneficiary;
        p.priceStep = v.priceStep;
        p.maxPrediction = v.maxPrediction;
        if (v.pace == Pace.Weekly) {
            p.t = BullsTF.Timings({
                drawInterval: 7 days,
                pickCutoff: 24 hours,
                minPickWindow: 24 hours,
                stallTimeout: 35 days,
                buyHaltAfter: 14 days,
                revealGrace: 1 hours
            });
        } else if (v.pace == Pace.Hourly || v.pace == Pace.ThreeHourly) {
            bool hourly = v.pace == Pace.Hourly;
            p.ticketPrice = 1e6;       // $1
            p.totalDraws = 156;        // 6.5 days hourly, 19.5 days three-hourly
            p.maxPerWallet = 10;       // wallets cost an automated player nothing; the price limits play
            // A FIELD THE KEEPER CAN CREDIT BEFORE THE NEXT DRAW. One report a run, every three
            // minutes, is 20 an hour; a credit report looks at 100 tickets.
            p.maxField = hourly ? 1_500 : 4_500;
            // A STALL TIMEOUT OF TWO DAYS, well over the three-interval minimum, so a keeper
            // outage of a few hours does not let anyone close the game.
            p.t = BullsTF.Timings({
                drawInterval: hourly ? 1 hours : 3 hours,
                pickCutoff: hourly ? 20 minutes : 30 minutes,
                minPickWindow: hourly ? 20 minutes : 1 hours,
                stallTimeout: 2 days,
                buyHaltAfter: 1 days,
                revealGrace: hourly ? 10 minutes : 20 minutes
            });
        }
    }

    /// @notice Places the shipping SeasonArc if it is not there yet (SeasonArcCopy), then deploys
    ///         the game, which is linked to it.
    function deploy(Params memory p) internal returns (BullsTF) {
        SeasonArcCopy.place();
        return new BullsTF(
            p.usdc, p.priceFeed, p.sequencerFeed, p.beneficiary, p.ticketPrice, p.totalDraws,
            p.openingBps, p.maxField, p.minField, p.maxPerWallet, p.priceStep, p.maxPrediction,
            p.t, p.e, p.l
        );
    }
}
