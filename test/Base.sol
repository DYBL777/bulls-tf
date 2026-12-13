// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {Sealer} from "./Sealer.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {SeasonArcCopy} from "../script/SeasonArcCopy.sol";
import {MockUSDC, MockFeed, MockSequencer} from "./Mocks.sol";

/// @notice Shared fixture: the shipped ETH settings on mocks.
/// @dev    Tests read the clock with vm.getBlockTimestamp(), not block.timestamp. With the
///         optimizer on (the default profile), a read of block.timestamp after vm.warp in the
///         same test can return the time before the warp.
abstract contract Base is Sealer {
    uint256 internal constant U = 1e6;
    uint256 internal constant STEP = 1e6;          // one cent at 8 decimals
    int256 internal constant P0 = 3_000e8;         // $3,000

    MockUSDC internal usdc;
    MockFeed internal feed;
    MockSequencer internal seq;
    address internal owner = makeAddr("owner");
    address internal beneficiary = makeAddr("beneficiary");

    function setUp() public virtual {
        vm.warp(1_700_000_000);
        // The shipping SeasonArc, placed before any prank: placing it is a call, and a prank or
        // expected revert set for a deploy would otherwise land on it.
        SeasonArcCopy.place();
        usdc = new MockUSDC();
        feed = new MockFeed("ETH / USD");
        seq = new MockSequencer();
        seq.setUp(1);
        feed.push(P0, vm.getBlockTimestamp());
        g = _deploy(_params());
    }

    function _params() internal view virtual returns (BullsSettings.Params memory p) {
        p = BullsSettings.ethBase(beneficiary);
        p.usdc = address(usdc);
        p.priceFeed = address(feed);
        p.sequencerFeed = address(seq);
    }

    function _deploy(BullsSettings.Params memory p) internal returns (BullsTF d) {
        vm.prank(owner);
        d = BullsSettings.deploy(p);
    }

    // ── Game helpers ──────────────────────────────────────────────────────────

    function _start() internal {
        vm.prank(owner);
        g.startGame(vm.getBlockTimestamp() + 3 days);
    }

    /// @dev Whether the suite runs on the shipping compiler settings (the default profile). Gas
    ///      limits the workflow sends are held only there: code built without the optimizer costs
    ///      more gas.
    function _shipping() internal view returns (bool) {
        return keccak256(bytes(vm.envOr("FOUNDRY_PROFILE", string("default")))) == keccak256("default");
    }

    function _wallet(uint256 i) internal pure returns (address) {
        return address(uint160(0xB0000000 + i));
    }

    function _fund(address w, uint256 amount) internal {
        usdc.mint(w, amount);
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
    }

    /// @dev Buys one ticket for wallet `i` at `prediction` steps, funding exactly what it costs.
    function _buy(uint256 i, uint256 prediction) internal returns (uint256 id) {
        address w = _wallet(i);
        uint256 cost = g.quoteTicket(w);
        usdc.mint(w, cost);
        if (usdc.allowance(w, address(g)) == 0) {
            vm.prank(w);
            usdc.approve(address(g), type(uint256).max);
        }
        vm.prank(w);
        id = _tb(prediction);
    }

    function _slot() internal view returns (uint256 slot) {
        (, , slot, , , ) = g.epochInfo(g.currentEpoch());
    }

    function _openTickets() internal view returns (uint256 n) {
        (, , , n, , ) = g.epochInfo(g.currentEpoch());
    }

    /// @dev Moves to the open draw's slot if it has not come, publishes `answer` at the slot (or
    ///      now, if later) and settles it fully.
    function _settleAt(int256 answer) internal returns (uint80 rid) {
        uint256 slot = _slot();
        if (vm.getBlockTimestamp() < slot) vm.warp(slot);
        rid = feed.push(answer, vm.getBlockTimestamp());
        _waitForOpening(slot);
        g.settleDraw(rid);
        _finishWalk();
    }

    /// @dev Settlement waits REVEAL_GRACE past the slot while any ticket is still sealed.
    function _waitForOpening(uint256 slot) internal {
        uint256 ep = g.currentEpoch();
        (, , , uint256 n, , ) = g.epochInfo(ep);
        if (g.revealedIn(ep) < n) {
            uint256 t = slot + g.REVEAL_GRACE();
            if (vm.getBlockTimestamp() < t) vm.warp(t);
        }
    }

    function _finishWalk() internal returns (uint256 calls) {
        while (g.phase() == BullsTF.Phase.SETTLING) {
            g.continueSettle();
            calls++;
            require(calls < 5_000, "walk does not finish");
        }
    }

    function _cancelOpen() internal {
        uint256 slot = _slot();
        if (vm.getBlockTimestamp() < slot) vm.warp(slot);
        (, , , uint256 n, , ) = g.epochInfo(g.currentEpoch());
        if (n - g.freeTicketsIn(g.currentEpoch()) >= g.MIN_FIELD()) _waitForOpening(slot);
        g.settleDraw(0);
    }

    function _settleIds(uint256 from, uint256 to) internal {
        uint256[] memory ids = new uint256[](to - from + 1);
        for (uint256 i; i < ids.length; i++) ids[i] = from + i;
        g.settleTickets(ids);
    }

    function _held() internal view returns (uint256) { return usdc.balanceOf(address(g)); }

    function _assertBooks() internal view {
        (uint256 held, uint256 owed, bool ok) = g.solvency();
        assertTrue(ok, "insolvent");
        assertEq(held, owed, "held != allocated");
    }
}
