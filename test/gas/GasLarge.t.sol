// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "../Base.sol";
import {BullsTF} from "../../src/BullsTF.sol";
import {BullsSettings} from "../../script/BullsSettings.sol";

/**
 * @notice Settlement gas at the field cap, 111,111 tickets. Seating that many tickets one
 *         transaction each is too slow to run routinely, so these run in one transaction and
 *         mark the game's storage cold (vm.cool) before each settlement call, which charges each
 *         storage read as the first read of a fresh transaction would be.
 *         test_method_agrees_10000_sd5000 runs the 10,000-ticket case this way so it can be set
 *         beside GasTest's isolated figure. After each settlement every ticket's tier is read back
 *         against the winner counts and the books are checked. Runs only under
 *         FOUNDRY_PROFILE=gaslarge.
 */
contract GasLargeTest is Base {
    function setUp() public override {
        if (keccak256(bytes(vm.envOr("FOUNDRY_PROFILE", string("")))) != keccak256("gaslarge")) {
            vm.skip(true);
        }
        super.setUp();
    }

    function _pred(uint256 seed, uint256 i, uint256 sdCents) internal pure returns (uint256) {
        uint256 r = uint256(keccak256(abi.encode(seed, i)));
        uint256 sum;
        for (uint256 k; k < 4; k++) { sum += (r >> (k * 64)) % 1_000_000; }
        int256 z = int256(sum) - 2_000_000;
        // 577,350 is the standard deviation of the sum of four uniforms on 0..1e6 (GasTest._pred).
        return uint256(int256(300_000) + (z * int256(sdCents)) / 577_350);
    }

    function _seat(uint256 n, uint256 sdCents) internal {
        vm.pauseGasMetering();
        for (uint256 i; i < n; i++) {
            address w = _wallet(i);
            usdc.mint(w, 10 * U);
            vm.prank(w);
            usdc.approve(address(g), type(uint256).max);
            vm.prank(w);
            _tb(_pred(n, i, sdCents));
        }
        vm.resumeGasMetering();
    }

    function _measured(bool first, uint80 rid) internal returns (uint256 used) {
        vm.cool(address(g));
        uint256 before = gasleft();
        if (first) g.settleDraw(rid); else g.continueSettle();
        used = before - gasleft();
    }

    function _settleReport(string memory label) internal returns (uint256 calls, uint256 maxGas) {
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        maxGas = _measured(true, rid);
        calls = 1;
        while (g.phase() == BullsTF.Phase.SETTLING) {
            uint256 used = _measured(false, 0);
            if (used > maxGas) maxGas = used;
            calls++;
        }
        emit log_named_string("case", label);
        emit log_named_uint("  settlement calls", calls);
        emit log_named_uint("  heaviest call, gas", maxGas);
        _checkResolved();
    }

    /// @dev The draw just settled is right as well as affordable: resolved, owing exactly its
    ///      prize per winner times the winner counts, every ticket's tier read back to the same
    ///      counts, and the books exact. Not metered.
    function _checkResolved() internal {
        vm.pauseGasMetering();
        uint256 epoch = g.currentEpoch() - 1;
        (, BullsTF.Status st, , uint256 n, , uint256[3] memory ph) = g.epochInfo(epoch);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED), "resolved");
        uint256[3] memory c = g.winnerCounts(n);
        assertEq(g.prizesOwed(), ph[0] * c[0] + ph[1] * c[1] + ph[2] * c[2], "owed");
        uint256[4] memory seen;
        uint256 last = g.ticketCount();
        for (uint256 id = last - n + 1; id <= last; id++) {
            (uint256 tier,) = g.tierOf(id);
            seen[tier]++;
        }
        assertEq(seen[0], c[0], "tier one count");
        assertEq(seen[1], c[1], "tier two count");
        assertEq(seen[2], c[2], "tier three count");
        assertEq(seen[3], n - c[0] - c[1] - c[2], "losing tickets");
        _assertBooks();
        vm.resumeGasMetering();
    }

    function test_method_agrees_10000_sd5000() public {
        _start(); _seat(10_000, 5_000);
        _settleReport("10,000 tickets, sd $50 (cold-marked, one transaction)");
    }

    function test_gas_settle_111111_sd5000() public {
        _start(); _seat(111_111, 5_000);
        (, uint256 m) = _settleReport("111,111 tickets, sd $50");
        assertLt(m, 10_000_000);
    }

    /// @dev Every ticket on its own cent, packed around the price: the shape with the most
    ///      distinct predictions inside the winning band, and the most settlement calls measured.
    function test_gas_settle_111111_everyCentDistinct() public {
        _start();
        vm.pauseGasMetering();
        uint256 lo = 300_000 - uint256(111_111) / 2;
        for (uint256 i; i < 111_111; i++) {
            address w = _wallet(i);
            usdc.mint(w, 10 * U);
            vm.prank(w);
            usdc.approve(address(g), type(uint256).max);
            vm.prank(w);
            _tb(lo + i);
        }
        vm.resumeGasMetering();
        (, uint256 m) = _settleReport("111,111 tickets, every one on its own cent");
        assertLt(m, 10_000_000);
    }

    function test_gas_settle_111111_sd20000() public {
        _start(); _seat(111_111, 20_000);
        (, uint256 m) = _settleReport("111,111 tickets, sd $200");
        assertLt(m, 10_000_000);
    }
}

/// @notice The same field-cap cases with winners at a quarter of the field, the most the
///         constructor allows (the shipped share is a tenth): the walk ranks and the scan places
///         two and a half times as many winners.
contract GasLargeQuarterTest is GasLargeTest {
    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.e.t3WinBps = 2_100;   // 1% + 3% + 21% = 25%
    }
}
