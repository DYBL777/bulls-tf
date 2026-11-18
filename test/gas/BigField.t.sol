// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "../Base.sol";
import {BullsTF} from "../../src/BullsTF.sol";
import {BullsSettings} from "../../script/BullsSettings.sol";

/**
 * @notice One whole draw past the shipped field cap, up to the contract's own ceiling of 1,111,110
 *         tickets, on the shipped ETH settings with the cap raised. Measured as GasLargeTest
 *         measures: the tickets are seated with gas metering paused, and the game's storage is
 *         marked cold (vm.cool) before each settlement call. After the draw the prizes owed are
 *         checked against the winner counts and the books are checked.
 *
 *         These need several GB of memory and minutes each, so they run only under
 *         FOUNDRY_PROFILE=gaslarge with BIG_FIELD=true, one at a time:
 *
 *             BIG_FIELD=true FOUNDRY_PROFILE=gaslarge forge test --match-path test/gas/BigField.t.sol --threads 1 -vv
 *
 *         A field of 1,111,110 tickets each on its own cent did not complete on a machine with
 *         7 GB of memory; 555,555 is the largest of that shape measured here.
 */
contract BigFieldTest is Base {
    uint256 internal constant CEILING = 1_111_110;

    function setUp() public override {
        if (
            keccak256(bytes(vm.envOr("FOUNDRY_PROFILE", string("")))) != keccak256("gaslarge")
                || !vm.envOr("BIG_FIELD", false)
        ) vm.skip(true);
        super.setUp();
        BullsSettings.Params memory p = BullsSettings.ethBase(beneficiary);
        p.usdc = address(usdc);
        p.priceFeed = address(feed);
        p.sequencerFeed = address(seq);
        p.maxField = CEILING;
        g = _deploy(p);
    }

    /// @dev sdCents 0 puts every ticket on its own cent, from $0.01 upwards; otherwise a rough
    ///      normal spread around $3,000 (as GasLargeTest._pred).
    function _pred(uint256 seed, uint256 i, uint256 sdCents) internal pure returns (uint256) {
        if (sdCents == 0) return 1 + i;
        uint256 r = uint256(keccak256(abi.encode(seed, i)));
        uint256 sum;
        for (uint256 k; k < 4; k++) { sum += (r >> (k * 64)) % 1_000_000; }
        int256 z = int256(sum) - 2_000_000;
        return uint256(int256(300_000) + (z * int256(sdCents)) / 577_350);
    }

    /// @dev Seats tickets from `from` up to but not including `to` in its own call, so the test's
    ///      memory is released between batches (one frame seating a million tickets hits
    ///      Foundry's memory limit).
    function seatBatch(uint256 n, uint256 from, uint256 to, uint256 sd) external {
        for (uint256 i = from; i < to; i++) {
            address w = _wallet(i);
            usdc.mint(w, 10 * U);
            vm.startPrank(w);
            usdc.approve(address(g), type(uint256).max);
            g.buyTicket(_pred(n, i, sd));
            vm.stopPrank();
        }
    }

    function _run(uint256 n, uint256 sd, string memory label) internal {
        _start();
        vm.pauseGasMetering();
        for (uint256 from; from < n; from += 50_000) {
            this.seatBatch(n, from, from + 50_000 > n ? n : from + 50_000, sd);
        }
        vm.resumeGasMetering();
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        vm.cool(address(g));
        uint256 before = gasleft();
        g.settleDraw(rid);
        uint256 heaviest = before - gasleft();
        uint256 calls = 1;
        while (g.phase() == BullsTF.Phase.SETTLING) {
            vm.cool(address(g));
            before = gasleft();
            g.continueSettle();
            uint256 used = before - gasleft();
            if (used > heaviest) heaviest = used;
            calls++;
        }
        vm.pauseGasMetering();
        (, BullsTF.Status st, , uint256 sold, , uint256[3] memory heads) = g.epochInfo(g.currentEpoch() - 1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        assertEq(sold, n);
        uint256[3] memory c = g.winnerCounts(n);
        assertEq(g.prizesOwed(), heads[0] * c[0] + heads[1] * c[1] + heads[2] * c[2], "prizes owed");
        _assertBooks();
        assertLt(heaviest, 7_000_000, "every call under 7M gas");
        emit log_named_string("case", label);
        emit log_named_uint("  settlement calls", calls);
        emit log_named_uint("  heaviest call", heaviest);
    }

    function test_250000_sd5000() public { _run(250_000, 5_000, "250,000, sd $50"); }
    function test_500000_sd5000() public { _run(500_000, 5_000, "500,000, sd $50"); }
    function test_ceiling_sd5000() public { _run(CEILING, 5_000, "1,111,110, sd $50"); }
    function test_ceiling_sd20000() public { _run(CEILING, 20_000, "1,111,110, sd $200"); }
    function test_555555_everyCent() public { _run(555_555, 0, "555,555, every ticket on its own cent"); }
}
