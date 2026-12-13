// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {Vm} from "forge-std/Vm.sol";
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {SeasonArc} from "season-arc/SeasonArc.sol";
import {BullsSettings} from "../script/BullsSettings.sol";

/// @notice Stands in for SeasonArc at its linked address and sizes every draw to nothing, which
///         the shipped library is not expected to do while a draw's own money is in the pot.
contract ZeroSizer {
    function size(uint256, uint256, uint256, uint256, uint256, uint256) external pure returns (uint256, uint8) {
        return (0, uint8(SeasonArc.Bind.POT));
    }
}

/**
 * @notice Four seasons replayed against sim/bulls.py, one of them closed by the stall hatch. The
 *         model computes every figure in unbounded integers; the files in test/data are its
 *         output (sim/traces.py). Each epoch here seats the same wallets, and every figure the
 *         model wrote must match to the unit: what the field paid, the amount sized, the SeasonArc rule that sized it, each tier's prize per
 *         head, the pot after, the treasury, the refunds owed. Then every ticket is settled and
 *         claimed, and the contract must end holding exactly the treasury. A fifth season leaves
 *         tickets sealed through settlement, so tiers fill short and the closing draw shares its
 *         short tier among the winners found.
 */
contract SeasonTest is Base {
    function _num(string memory s) internal pure returns (uint256) { return vm.parseUint(s); }

    function _replay(string memory name) internal {
        string memory path = string.concat("test/data/trace_", name, ".txt");
        uint256 epochs = _num(vm.readLine(path));
        _start();
        uint256 wallets;
        for (uint256 e; e < epochs; e++) {
            string[] memory f = vm.split(vm.readLine(path), " ");
            uint256 n = _num(f[0]);
            uint256 status = _num(f[1]);
            uint256 shut = _num(f[11]);
            if (n > wallets) wallets = n;
            uint256 potBefore = g.prizePot();
            uint256 escrowBefore = g.treasuryEscrow();
            for (uint256 w; w < n; w++) {
                uint256 pred = 290_000 + uint256(keccak256(abi.encode(name, e, w))) % 20_000;
                if (w < n - shut) _buy(w, pred);
                else _buyLeftSealed(w, pred);
            }
            uint256 paid = (g.prizePot() - potBefore) + (g.treasuryEscrow() - escrowBefore);
            assertEq(paid, _num(f[2]), "paid");
            uint256 ep = g.currentEpoch();
            if (status == 3) {
                vm.warp(_slot() + 14 days);
                g.closeStalledGame();
                assertEq(g.sweepRate(), _num(f[3]), "sweep rate");
                assertEq(g.beneficiaryOwed(), _num(f[5]), "beneficiary");
            } else {
                vm.recordLogs();
                _settleAt(int256(3_000e8 + int256(uint256(keccak256(abi.encode(name, e))) % 1_000e8)));
                (, BullsTF.Status st, , , , uint256[3] memory ph) = g.epochInfo(ep);
                if (status == 2) {
                    assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED), "cancelled");
                } else {
                    assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED), "resolved");
                    assertEq(g.lastPaidAmount(), _num(f[3]), "amount");
                    assertEq(_bind(), _num(f[4]), "SeasonArc rule");
                    assertEq(ph[0], _num(f[5]), "tier one per head");
                    assertEq(ph[1], _num(f[6]), "tier two per head");
                    assertEq(ph[2], _num(f[7]), "tier three per head");
                }
            }
            assertEq(g.prizePot(), _num(f[8]), "pot after");
            assertEq(g.treasuryBalance(), _num(f[9]), "treasury");
            assertEq(g.refundsOwed(), _num(f[10]), "refunds owed");
            _assertBooks();
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _drain(wallets);
    }

    /// @dev Buys one sealed ticket for wallet `i` that nobody opens.
    function _buyLeftSealed(uint256 i, uint256 pred) internal {
        address w = _wallet(i);
        usdc.mint(w, g.TICKET_PRICE());
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        vm.prank(w);
        g.buyTicket(_ep(), _sealFor(w, pred, bytes32(i + 1)), "", bytes32(0), "");
    }

    /// @dev The SeasonArc rule in the DrawSized event of the settlement just recorded.
    function _bind() internal view returns (uint256) {
        Vm.Log[] memory logs = vm.getRecordedLogs();
        bytes32 sig = keccak256("DrawSized(uint256,uint256,uint80,uint256,uint256,uint8)");
        for (uint256 i; i < logs.length; i++) {
            if (logs[i].topics[0] == sig) {
                (, , , uint8 bind) = abi.decode(logs[i].data, (uint80, uint256, uint256, uint8));
                return bind;
            }
        }
        revert("no DrawSized");
    }

    /// @dev Settles every ticket and makes every claim; the contract must end holding exactly
    ///      the treasury, and nothing once the treasury is withdrawn.
    function _drain(uint256 wallets) internal {
        uint256 total = g.ticketCount();
        for (uint256 from = 1; from <= total; from += 1_000) {
            _settleIds(from, from + 999 > total ? total : from + 999);
        }
        assertEq(g.prizesOwed(), 0, "prizes owed after every ticket settled");
        assertEq(g.refundsOwed(), 0, "refunds owed after every ticket settled");
        for (uint256 w; w < wallets; w++) {
            (, , , , , , , , uint256 credit) = g.players(_wallet(w));
            if (credit > 0) { vm.prank(_wallet(w)); g.claimPrize(); }
            if (g.sweepRate() > 0) {
                vm.prank(_wallet(w));
                try g.claimSweep() {} catch {}
            }
        }
        assertEq(g.totalUnclaimed(), 0);
        assertEq(g.sweepPool(), 0, "every sweep share claimed");
        if (g.beneficiaryOwed() > 0) g.claimResidue();
        assertEq(_held(), g.treasuryBalance(), "only the treasury is left");
        uint256 t = g.treasuryBalance();
        vm.prank(owner);
        g.withdrawTreasury(t, owner);
        assertEq(_held(), 0, "nothing stranded");
    }

    function test_flatSeasonMatchesTheModel() public { _replay("flat100"); }
    function test_growingSeasonMatchesTheModel() public { _replay("growth"); }
    function test_bumpySeasonWithCancelsAndALateCrowdMatchesTheModel() public { _replay("bumpy"); }
    function test_stalledSeasonMatchesTheModel() public { _replay("stall"); }

    /// @dev Free tickets are off here: the model does not track them, and an opened free ticket
    ///      would stand inside a tier line the model counts as short.
    function test_sealedSeasonWithShortTiersMatchesTheModel() public {
        BullsSettings.Params memory p = _params();
        p.l = BullsTF.FreeRules({freeMax: 0, freeFrom: 0, freeStep: 0});
        g = _deploy(p);
        _replay("sealed");
    }

    using stdStorage for StdStorage;

    /// @dev The last prize scaled to this draw's field can floor to zero only when that prize is
    ///      a few units of USDC; it is forced here. Unfloored, SeasonArc would read the zero as the
    ///      season's first draw and size the opening share of the pot.
    function test_aScaledAnchorThatFloorsToZeroIsNotReadAsTheOpeningDraw() public {
        _start();
        for (uint256 i; i < 100; i++) _buy(i, 300_000 + i);
        _settleAt(P0);
        stdstore.target(address(g)).sig("lastPaidAmount()").checked_write(uint256(1));
        stdstore.target(address(g)).sig("lastFieldSize()").checked_write(uint256(1_000));
        for (uint256 i; i < 100; i++) _buy(i, 300_000 + i);
        vm.recordLogs();
        _settleAt(P0);
        assertEq(_bind(), uint256(SeasonArc.Bind.ARC), "sized by the arc from an anchor of one");
        _assertBooks();
    }

    /// @dev A draw before the last that SeasonArc sizes to nothing is refunded in full and the
    ///      same draw reopens, after a valid round is named.
    function test_aDrawSizedToNothingIsRefundedAndReruns() public {
        _start();
        for (uint256 i; i < 100; i++) _buy(i, 300_000 + i);
        vm.etch(address(SeasonArc), type(ZeroSizer).runtimeCode);
        vm.warp(_slot());
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        g.settleDraw(rid);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
        assertEq(g.currentDraw(), 1);
        assertEq(g.currentEpoch(), 2);
        assertEq(g.refundsOwed(), 1_000 * U);
        assertEq(g.prizePot(), 0);
        assertEq(g.treasuryEscrow(), 0);
        assertEq(g.lastPaidAmount(), 0, "a refunded draw sets no anchor");
        _assertBooks();
    }
}
