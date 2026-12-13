// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {VmSafe} from "forge-std/Vm.sol";
import {BullsTF} from "../src/BullsTF.sol";

/// @notice Test helpers that buy sealed tickets and open them at once, so a test can think in
///         predictions. Each helper acts as the pending prank (or as this contract with none) and
///         makes its first call into the game, so an expectRevert set before it lands on that call.
abstract contract Sealer is Test {
    BullsTF internal g;
    uint256 internal sealNonce;

    function _who() internal returns (address who) {
        (VmSafe.CallerMode mode, address sender, ) = vm.readCallers();
        who = (mode == VmSafe.CallerMode.Prank || mode == VmSafe.CallerMode.RecurrentPrank) ? sender : address(this);
    }

    /// @dev The open epoch, for a buy to name. Read from storage, not called, so a pending prank or
    ///      expectRevert is left for the buy itself. Slot 4 is currentEpoch (forge inspect
    ///      storageLayout); test_theEpochHelperReadsCurrentEpoch pins it.
    function _ep() internal view returns (uint256) {
        return uint256(vm.load(address(g), bytes32(uint256(4))));
    }

    function _secret(address who, uint256 pred) internal returns (bytes32) {
        return keccak256(abi.encode("secret", who, pred, ++sealNonce));
    }

    function _sealFor(address who, uint256 pred, bytes32 secret) internal pure returns (bytes32) {
        return keccak256(abi.encode(who, pred, secret));
    }

    function _openAs(address who, uint256 id, uint256 pred, bytes32 secret) internal {
        if (id == 0) return;
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = pred; ss[0] = secret;
        vm.prank(who);
        g.reveal(ids, ps, ss);
    }

    /// @dev Buys with prediction `pred` and opens it. Zero is a zero seal (reuse the last pick).
    function _tb(uint256 pred) internal returns (uint256 id) {
        address who = _who();
        bytes32 secret = _secret(who, pred);
        bytes32 seal = pred == 0 ? bytes32(0) : _sealFor(who, pred, secret);
        id = g.buyTicket(_ep(), seal, "", bytes32(0), "");
        if (pred != 0) _openAs(who, id, pred, secret);
        if (id != 0 && pred != 0 && g.ticketCount() > id) _openAs(who, id + 1, pred, secret);
    }

    function _tbw(uint256 pred) internal returns (uint256 id) {
        address who = _who();
        bytes32 secret = _secret(who, pred);
        bytes32 seal = pred == 0 ? bytes32(0) : _sealFor(who, pred, secret);
        id = g.buyTicketWithWinnings(_ep(), seal, "", bytes32(0), "");
        if (pred != 0) _openAs(who, id, pred, secret);
        if (id != 0 && pred != 0 && g.ticketCount() > id) _openAs(who, id + 1, pred, secret);
    }

    /// @dev Buys sealed and leaves the ticket sealed; returns the id, seal and secret.
    function _tbSealed(uint256 pred) internal returns (uint256 id, bytes32 secret) {
        address who = _who();
        secret = _secret(who, pred);
        id = g.buyTicket(_ep(), _sealFor(who, pred, secret), "", bytes32(0), "");
    }



    // Non-reverting forms for handlers: they return the revert data instead of throwing it.

    function _openTry(address who, uint256 id, uint256 pred, bytes32 secret) internal returns (bool ok, bytes memory err) {
        uint256[] memory ids = new uint256[](1);
        uint256[] memory ps = new uint256[](1);
        bytes32[] memory ss = new bytes32[](1);
        ids[0] = id; ps[0] = pred; ss[0] = secret;
        vm.prank(who);
        try g.reveal(ids, ps, ss) { ok = true; } catch (bytes memory e) { err = e; }
    }

    function _tbTry(address who, uint256 pred, bool winnings) internal returns (bool ok, bytes memory err) {
        bytes32 secret = _secret(who, pred);
        bytes32 seal = _sealFor(who, pred, secret);
        uint256 id;
        vm.prank(who);
        if (winnings) {
            try g.buyTicketWithWinnings(_ep(), seal, "", bytes32(0), "") returns (uint256 i) { id = i; } catch (bytes memory e) { return (false, e); }
        } else {
            try g.buyTicket(_ep(), seal, "", bytes32(0), "") returns (uint256 i) { id = i; } catch (bytes memory e) { return (false, e); }
        }
        (ok, err) = _openTry(who, id, pred, secret);
        if (ok && g.ticketCount() > id) (ok, err) = _openTry(who, id + 1, pred, secret);
    }

    /// @dev Buys a paid ticket at `pred` with its free ticket, if one is due, sealed at `freePred`
    ///      (zero: on the paid pick). Opens both. Returns the paid id and the free id (0 if none).
    function _tbf(uint256 pred, uint256 freePred) internal returns (uint256 id, uint256 fid) {
        address who = _who();
        bytes32 secret = _secret(who, pred);
        bytes32 seal = pred == 0 ? bytes32(0) : _sealFor(who, pred, secret);
        bytes32 fsecret = _secret(who, freePred);
        bytes32 fseal = freePred == 0 ? bytes32(0) : _sealFor(who, freePred, fsecret);
        id = g.buyTicket(_ep(), seal, "", fseal, "");
        if (id != 0 && g.ticketCount() > id) fid = id + 1;
        if (pred != 0) _openAs(who, id, pred, secret);
        if (fid != 0) {
            if (freePred != 0) _openAs(who, fid, freePred, fsecret);
            else if (pred != 0) _openAs(who, fid, pred, secret);
        }
    }

    function _tbfTry(address who, uint256 pred, uint256 freePred) internal returns (bool ok, bytes memory err) {
        bytes32 secret = _secret(who, pred);
        bytes32 fsecret = _secret(who, freePred);
        bytes32 fseal = freePred == 0 ? bytes32(0) : _sealFor(who, freePred, fsecret);
        uint256 id;
        vm.prank(who);
        try g.buyTicket(_ep(), _sealFor(who, pred, secret), "", fseal, "") returns (uint256 i) { id = i; } catch (bytes memory e) { return (false, e); }
        (ok, err) = _openTry(who, id, pred, secret);
        if (!ok || g.ticketCount() == id) return (ok, err);
        return freePred == 0 ? _openTry(who, id + 1, pred, secret) : _openTry(who, id + 1, freePred, fsecret);
    }
}
