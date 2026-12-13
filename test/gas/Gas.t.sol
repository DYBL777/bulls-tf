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
            _tb(_pred(n, i, sdCents));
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

    /// @dev A 256-byte stand-in for the drand-locked prediction and secret. The contract does not
    ///      read it; it is carried in calldata and the TicketBought event, so its size sets part of
    ///      a buy's cost. A real lock's size depends on the encoding the client uses.
    /// @dev A stand-in for a drand lock, a byte over the 641 that script/opener/lock.mjs makes, and
    ///      like a real one (armored text) with no zero bytes.
    function _lock() internal pure returns (bytes memory b) {
        b = new bytes(642);
        for (uint256 i; i < b.length; i++) b[i] = bytes1(uint8(0x41 + (i % 26)));
    }

    /// @dev Sealed buys, then the keeper opening them once picks close, one call per ticket.
    function test_gas_buy() public {
        _start();
        address[3] memory w = [_wallet(1), _wallet(2), _wallet(3)];
        uint256[3] memory pred = [uint256(300_000), 300_000, 300_001];
        uint256[3] memory id;
        bytes32[3] memory sec;
        for (uint256 i; i < 3; i++) {
            _fund(w[i], 100 * U);
            sec[i] = bytes32(i + 1);
            vm.prank(w[i]);
            id[i] = g.buyTicket(_ep(), _sealFor(w[i], pred[i], sec[i]), _lock(), bytes32(0), "");
            if (i == 0) emit log_named_uint("buyTicket, sealed, the draw's first ticket, gas", vm.lastCallGas().gasTotalUsed);
            if (i == 1) emit log_named_uint("buyTicket, sealed, a later ticket, gas", vm.lastCallGas().gasTotalUsed);
        }
        vm.warp(g.picksCloseAt());
        string[3] memory label = [
            "reveal, 1 ticket, the first in a new stretch of 256 predictions, gas",
            "reveal, 1 ticket, on a prediction already open, gas",
            "reveal, 1 ticket, a new prediction in an occupied stretch, gas"
        ];
        for (uint256 i; i < 3; i++) {
            uint256[] memory ids = new uint256[](1);
            uint256[] memory ps = new uint256[](1);
            bytes32[] memory ss = new bytes32[](1);
            ids[0] = id[i]; ps[0] = pred[i]; ss[0] = sec[i];
            g.reveal(ids, ps, ss);
            emit log_named_uint(label[i], vm.lastCallGas().gasTotalUsed);
        }
    }

    /// @dev The keeper opening a whole draw of 100 sealed tickets, sd $50, in one call.
    function test_gas_reveal_100_sd5000() public {
        _start();
        uint256[] memory ids = new uint256[](100);
        uint256[] memory ps = new uint256[](100);
        bytes32[] memory ss = new bytes32[](100);
        for (uint256 i; i < 100; i++) {
            address w = _wallet(i);
            _fund(w, 10 * U);
            ps[i] = _pred(100, i, 5_000);
            ss[i] = bytes32(i + 1);
            vm.prank(w);
            ids[i] = g.buyTicket(_ep(), _sealFor(w, ps[i], ss[i]), _lock(), bytes32(0), "");
        }
        vm.warp(g.picksCloseAt());
        g.reveal(ids, ps, ss);
        emit log_named_uint("reveal, 100 tickets in one call, sd $50, gas", vm.lastCallGas().gasTotalUsed);
        assertEq(g.revealedIn(g.currentEpoch()), 100);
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
            (, , , , , , , , uint256 credit) = g.players(_wallet(i));
            if (credit > 0) {
                vm.prank(_wallet(i));
                g.claimPrize();
                emit log_named_uint("claimPrize, gas", vm.lastCallGas().gasTotalUsed);
                break;
            }
        }
    }

    /// @dev A buy with and without the free ticket it brings, past the gate in draw 12.
    function test_gas_buyWithItsFreeTicket() public {
        _start();
        for (uint256 d; d < 11; d++) {
            for (uint256 w; w < 100; w++) _buy(w, 299_950 + w);
            _settleAt(P0);
        }
        usdc.mint(_wallet(500), 100 * U);
        vm.prank(_wallet(500));
        usdc.approve(address(g), type(uint256).max);
        vm.prank(_wallet(500));
        g.buyTicket(_ep(), keccak256("fresh"), _lock(), bytes32(0), "");
        emit log_named_uint("buyTicket, sealed, no free ticket, gas", vm.lastCallGas().gasTotalUsed);
        usdc.mint(_wallet(0), 100 * U);
        vm.prank(_wallet(0));
        g.buyTicket(_ep(), keccak256("paid"), _lock(), keccak256("free"), _lock());
        emit log_named_uint("buyTicket, sealed, with its free ticket sealed apart, gas", vm.lastCallGas().gasTotalUsed);
        assertEq(g.freeTicketsIn(g.currentEpoch()), 1);
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        bytes32 sec = bytes32(uint256(7));
        usdc.mint(_wallet(1), 100 * U);
        vm.prank(_wallet(1));
        usdc.approve(address(g), type(uint256).max);
        vm.prank(_wallet(1));
        ids[0] = g.buyTicket(_ep(), keccak256(abi.encode(_wallet(1), uint256(300_100), sec)), _lock(), bytes32(0), "");
        emit log_named_uint("buyTicket, sealed, its free ticket on the same seal, gas", vm.lastCallGas().gasTotalUsed);
        ps[0] = 300_100; ss[0] = sec;
        vm.prank(_wallet(1));
        g.reveal(ids, ps, ss);
        emit log_named_uint("reveal by its buyer, 1 ticket, gas", vm.lastCallGas().gasTotalUsed);
        assertEq(g.freeTicketsIn(g.currentEpoch()), 2, "wallet 1's buy brought one too");
    }
}
