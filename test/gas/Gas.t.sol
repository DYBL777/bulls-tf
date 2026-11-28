// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "../Base.sol";
import {BullsTF} from "../../src/BullsTF.sol";
import {BullsSettings} from "../../script/BullsSettings.sol";
import {MockProxy} from "../Mocks.sol";

/**
 * @notice Gas on the shipping compiler settings, every call its own transaction. Figures are
 *         execution gas as the EVM reports it for the call, without the 21,000 base cost of a
 *         transaction or its calldata. Runs only under FOUNDRY_PROFILE=gas.
 *
 *         Crowd shapes are assumptions, not measurements: predictions spread roughly normally
 *         around the settled price with the stated standard deviation, in cents.
 */
contract GasTest is Base {
    function setUp() public override {
        if (keccak256(bytes(vm.envOr("FOUNDRY_PROFILE", string("")))) != keccak256("gas")) {
            vm.skip(true);
        }
        super.setUp();
    }

    /// @dev Roughly normal: the sum of four uniforms, scaled to `sdCents`.
    function _pred(uint256 seed, uint256 i, uint256 sdCents) internal pure returns (uint256) {
        uint256 r = uint256(keccak256(abi.encode(seed, i)));
        uint256 sum;
        for (uint256 k; k < 4; k++) { sum += (r >> (k * 64)) % 1_000_000; }
        // sum is 0..4e6 with mean 2e6 and standard deviation about 577,350.
        int256 z = int256(sum) - 2_000_000;
        int256 off = (z * int256(sdCents)) / 577_350;
        return uint256(int256(300_000) + off);
    }

    function _seat(uint256 n, uint256 sdCents) internal {
        for (uint256 i; i < n; i++) {
            address w = _wallet(i);
            usdc.mint(w, 10 * U);
            vm.prank(w);
            usdc.approve(address(g), type(uint256).max);
            vm.prank(w);
            g.buyTicket(_pred(n, i, sdCents));
        }
    }

    /// @dev Settles the open draw at $3,000.00 and reports each call.
    function _settleReport(string memory label) internal returns (uint256 calls, uint256 maxGas) {
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        g.settleDraw(rid);
        uint256 used = vm.lastCallGas().gasTotalUsed;
        calls = 1;
        maxGas = used;
        while (g.phase() == BullsTF.Phase.SETTLING) {
            g.continueSettle();
            used = vm.lastCallGas().gasTotalUsed;
            if (used > maxGas) maxGas = used;
            calls++;
        }
        emit log_named_string("case", label);
        emit log_named_uint("  settlement calls", calls);
        emit log_named_uint("  heaviest call, gas", maxGas);
    }

    function test_gas_buy() public {
        _start();
        address a = _wallet(1);
        address b = _wallet(2);
        address c = _wallet(3);
        _fund(a, 100 * U); _fund(b, 100 * U); _fund(c, 100 * U);
        vm.prank(a); g.buyTicket(300_000);
        emit log_named_uint("first ticket in a new price range, gas", vm.lastCallGas().gasTotalUsed);
        vm.prank(b); g.buyTicket(300_000);
        emit log_named_uint("ticket on an occupied prediction, gas", vm.lastCallGas().gasTotalUsed);
        vm.prank(c); g.buyTicket(300_001);
        emit log_named_uint("ticket on a new prediction in an occupied range, gas", vm.lastCallGas().gasTotalUsed);
        assertLt(vm.lastCallGas().gasTotalUsed, 300_000);   // the last buy only; a loose bound
    }

    function test_gas_settle_100_sd5000() public {
        _start(); _seat(100, 5_000);
        (, uint256 m) = _settleReport("100 tickets, sd $50");
        assertLt(m, 10_000_000);
    }

    /// @dev The same draw with the feed behind a proxy stand-in whose aggregator reports bounds,
    ///      so the answer-bounds reads reach a second contract and succeed, as they would on a
    ///      real proxy.
    function test_gas_settle_100_sd5000_throughProxy() public {
        MockProxy proxy = new MockProxy(feed);
        feed.setBounds(int192(1), type(int192).max);
        BullsSettings.Params memory p = _params();
        p.priceFeed = address(proxy);
        g = _deploy(p);
        _start(); _seat(100, 5_000);
        (, uint256 m) = _settleReport("100 tickets, sd $50, feed behind a proxy");
        assertLt(m, 10_000_000);
    }

    function test_gas_settle_1000_sd5000() public {
        _start(); _seat(1_000, 5_000);
        (, uint256 m) = _settleReport("1,000 tickets, sd $50");
        assertLt(m, 10_000_000);
    }

    function test_gas_settle_10000_sd5000() public {
        _start(); _seat(10_000, 5_000);
        (, uint256 m) = _settleReport("10,000 tickets, sd $50");
        assertLt(m, 10_000_000);
    }

    /// @dev The adversarial shape: the field parked at the ceiling, so the walk crosses the
    ///      whole empty range from $3,000 to $1,000,000.
    function test_gas_settle_parkedAtTheCeiling() public {
        _start();
        uint256 max = g.MAX_PREDICTION();
        for (uint256 i; i < 100; i++) _buy(i, i < 5 ? 300_000 + i : max - i);
        (, uint256 m) = _settleReport("100 tickets, 95 at the ceiling");
        assertLt(m, 10_000_000);
    }

    function test_gas_claims() public {
        _start(); _seat(1_000, 5_000);
        _settleReport("claims fixture");
        uint256[] memory ids = new uint256[](100);
        for (uint256 i; i < 100; i++) ids[i] = i + 1;
        g.settleTickets(ids);
        emit log_named_uint("settleTickets, 100 tickets, gas", vm.lastCallGas().gasTotalUsed);
        uint256[] memory one = new uint256[](1);
        one[0] = 101;
        g.settleTickets(one);
        emit log_named_uint("settleTickets, 1 ticket, gas", vm.lastCallGas().gasTotalUsed);
        for (uint256 i; i < 100; i++) {
            (, , , , , , , uint256 credit) = g.players(_wallet(i));
            if (credit > 0) {
                vm.prank(_wallet(i));
                g.claimPrize();
                emit log_named_uint("claimPrize, gas", vm.lastCallGas().gasTotalUsed);
                break;
            }
        }
    }

    /// @dev A free ticket claimed by a wallet past the gate, and a pick changed, in draw 12.
    function test_gas_freeTicketAndChangedPick() public {
        _start();
        for (uint256 d; d < 11; d++) {
            for (uint256 w; w < 100; w++) _buy(w, 299_950 + w);
            _settleAt(P0);
        }
        uint256 id = _buy(0, 300_000);
        uint256[] memory preds = new uint256[](1);
        preds[0] = 300_050;
        vm.prank(_wallet(0));
        g.claimFreeTickets(preds);
        emit log_named_uint("claimFreeTickets, 1 ticket, gas", vm.lastCallGas().gasTotalUsed);
        vm.prank(_wallet(0));
        g.changePick(id, 300_100);
        emit log_named_uint("changePick, gas", vm.lastCallGas().gasTotalUsed);
        assertEq(g.freeTicketsIn(g.currentEpoch()), 1);
    }
}
