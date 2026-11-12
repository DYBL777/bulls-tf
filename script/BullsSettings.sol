// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {BullsTF} from "../src/BullsTF.sol";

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
        p.openingBps = 3_500;          // draw one is sized to 35% of the pot
        p.maxField = 111_111;
        p.minField = 100;
        p.maxPerWallet = 1;
        p.t = BullsTF.Timings({
            drawInterval: 72 hours,
            pickCutoff: 24 hours,
            minPickWindow: 24 hours,
            stallTimeout: 14 days,
            buyHaltAfter: 7 days
        });
        p.e = BullsTF.Economics({
            treasuryBps: 2_000,        // 20% of every ticket
            reseedBps: 1_000,          // 10% of every draw but the last returns to the pot
            t1PrizeBps: 3_600,         // draws but the last: T1 36%, T2 32%, T3 the rest, 22%
            t2PrizeBps: 3_200,
            t1WinBps: 100,             // winners: the closest 1%, the next 3%, the next 6%
            t2WinBps: 300,
            t3WinBps: 600,
            lateFromPct: 69,           // from draw 21 of 30 ...
            lateBelowBps: 3_450,       // ... a wallet that has played 10 or fewer draws ...
            lateMultBps: 22_500        // ... pays 2.25x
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
     *         counts round up, and in a small field that dilutes tier three. From 50 to 422
     *         tickets, 67 field sizes put draw one's tier-three prize under the $10 ticket, the
     *         lowest $8.75 at 71 tickets, and in a flat season at most two draws fall under it
     *         (ECONOMICS.md, "Demo settings"). The constructor's floor is 34 at these tier shares.
     *
     *         FIVE TICKETS PER WALLET, NOT ONE. Ten testers can fill a draw. A wallet may hold
     *         five predictions in one draw, so it covers more of the price range than a one-ticket
     *         wallet; the late-entry price still counts draws per wallet, not tickets.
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

    function deploy(Params memory p) internal returns (BullsTF) {
        return new BullsTF(
            p.usdc, p.priceFeed, p.sequencerFeed, p.beneficiary, p.ticketPrice, p.totalDraws,
            p.openingBps, p.maxField, p.minField, p.maxPerWallet, p.priceStep, p.maxPrediction,
            p.t, p.e
        );
    }
}
