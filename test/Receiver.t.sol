// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsKeeperReceiver} from "../cre/contracts/BullsKeeperReceiver.sol";
import {IReceiver} from "@chainlink/contracts/src/v0.8/keystone/interfaces/IReceiver.sol";

/// @notice The CRE receiver against a real BullsTF, with a pretend forwarder in place of
///         Chainlink's. Every test sends reports the way the forwarder would; nothing calls the
///         game's open functions directly except where a test says so.
contract ReceiverTest is Base {
    BullsKeeperReceiver internal r;
    address internal fwd = makeAddr("forwarder");

    BullsKeeperReceiver.Action internal constant NONE = BullsKeeperReceiver.Action.NONE;
    BullsKeeperReceiver.Action internal constant SETTLE = BullsKeeperReceiver.Action.SETTLE;
    BullsKeeperReceiver.Action internal constant CONTINUE = BullsKeeperReceiver.Action.CONTINUE;
    BullsKeeperReceiver.Action internal constant CREDIT = BullsKeeperReceiver.Action.CREDIT;

    function setUp() public override {
        super.setUp();
        r = new BullsKeeperReceiver(g, fwd);
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    function _meta() internal pure returns (bytes memory) {
        return new bytes(0);
    }

    function _send(BullsKeeperReceiver.Action a, uint256 arg) internal {
        vm.prank(fwd);
        r.onReport(_meta(), abi.encode(block.chainid, uint8(a), arg));
    }

    function _act() internal view returns (BullsKeeperReceiver.Action a) {
        (a, , , , ) = r.nextAction();
    }

    /// @dev Buys `n` tickets in the open draw, one per wallet, predictions spread near the price.
    function _fill(uint256 n, uint256 salt) internal {
        for (uint256 i; i < n; i++) _buy(i, 300_000 + ((i * 7 + salt) % 60));
    }

    function _toSlot() internal {
        uint256 slot = _slot();
        if (vm.getBlockTimestamp() < slot) vm.warp(slot);
    }

    /// @dev Runs one draw the way a workflow would: settle on the round at the slot, carry the
    ///      walk on, credit what is due. Returns the number of credit reports it took.
    function _runDraw() internal returns (uint256 credits) {
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        (BullsKeeperReceiver.Action a, uint256 slot, bool need, , ) = r.nextAction();
        assertEq(uint8(a), uint8(SETTLE));
        assertEq(slot, _slot());
        assertTrue(need);
        _send(SETTLE, rid);
        uint256 guard;
        while (_act() == CONTINUE) {
            _send(CONTINUE, 0);
            require(++guard < 5_000, "walk does not finish");
        }
        while (_act() == CREDIT) {
            _send(CREDIT, 0);
            credits++;
            require(credits < 1_000, "credit does not finish");
        }
    }

    // ── Who may send, and what ────────────────────────────────────────────────

    function test_onlyTheForwarderMaySend() public {
        _start();
        vm.expectRevert(abi.encodeWithSelector(BullsKeeperReceiver.NotForwarder.selector, address(this)));
        r.onReport(_meta(), abi.encode(block.chainid, uint8(CREDIT), uint256(0)));
    }

    function test_aReportForAnotherChainIsRefused() public {
        _start();
        vm.prank(fwd);
        vm.expectRevert(abi.encodeWithSelector(BullsKeeperReceiver.WrongChain.selector, block.chainid + 1));
        r.onReport(_meta(), abi.encode(block.chainid + 1, uint8(CREDIT), uint256(0)));
    }

    function test_anUnknownActionOrAnOversizeRoundIsRefused() public {
        _start();
        vm.startPrank(fwd);
        vm.expectRevert(BullsKeeperReceiver.BadReport.selector);
        r.onReport(_meta(), abi.encode(block.chainid, uint8(0), uint256(0)));
        vm.expectRevert(BullsKeeperReceiver.BadReport.selector);
        r.onReport(_meta(), abi.encode(block.chainid, uint8(4), uint256(0)));
        vm.expectRevert(BullsKeeperReceiver.BadReport.selector);
        r.onReport(_meta(), abi.encode(block.chainid, uint8(SETTLE), uint256(type(uint80).max) + 1));
        vm.stopPrank();
    }

    function test_theReceiverIsAnErc165ReceiverForTheForwarder() public view {
        assertTrue(r.supportsInterface(type(IReceiver).interfaceId));
        assertTrue(r.supportsInterface(0x01ffc9a7));
        assertFalse(r.supportsInterface(0xffffffff));
    }

    function test_theConstructorRefusesAMissingGameOrForwarder() public {
        vm.expectRevert(BullsKeeperReceiver.InvalidAddress.selector);
        new BullsKeeperReceiver(BullsTF(address(0)), fwd);
        vm.expectRevert(BullsKeeperReceiver.InvalidAddress.selector);
        new BullsKeeperReceiver(BullsTF(makeAddr("nobody")), fwd);
        vm.expectRevert(BullsKeeperReceiver.InvalidAddress.selector);
        new BullsKeeperReceiver(g, address(0));
    }

    // ── The owner's two dials and the workflow pin ────────────────────────────

    function test_onlyTheOwnerChangesTheForwarderAndNeverToZero() public {
        address stranger = makeAddr("stranger");
        vm.prank(stranger);
        vm.expectRevert("Ownable: caller is not the owner");
        r.setForwarder(stranger);

        vm.expectRevert(BullsKeeperReceiver.InvalidAddress.selector);
        r.setForwarder(address(0));

        address other = makeAddr("otherForwarder");
        r.setForwarder(other);
        assertEq(r.forwarder(), other);
        // The old forwarder no longer works.
        vm.prank(fwd);
        vm.expectRevert(abi.encodeWithSelector(BullsKeeperReceiver.NotForwarder.selector, fwd));
        r.onReport(_meta(), abi.encode(block.chainid, uint8(CREDIT), uint256(0)));
    }

    function test_ownershipMovesInTwoStepsAndCannotBeRenounced() public {
        address next = makeAddr("next");
        r.transferOwnership(next);
        assertEq(r.owner(), address(this));
        vm.prank(next);
        r.acceptOwnership();
        assertEq(r.owner(), next);

        vm.prank(next);
        vm.expectRevert(BullsKeeperReceiver.RenounceDisabled.selector);
        r.renounceOwnership();
    }

    function _metaFor(bytes32 id, address wfOwner, bool withReportId) internal pure returns (bytes memory m) {
        m = abi.encodePacked(id, bytes10("bulls"), wfOwner);
        if (withReportId) m = abi.encodePacked(m, bytes2(0x0001));
    }

    function test_theWorkflowPinChecksTheIdAndTheOwnerFromTheMetadata() public {
        _start();
        _fill(10, 0);
        _toSlot();
        bytes32 id = keccak256("workflow");
        address wfOwner = makeAddr("workflowOwner");
        r.setExpectedWorkflowId(id);
        r.setExpectedWorkflowOwner(wfOwner);
        bytes memory report = abi.encode(block.chainid, uint8(SETTLE), uint256(0));

        vm.startPrank(fwd);
        vm.expectRevert(BullsKeeperReceiver.ShortMetadata.selector);
        r.onReport(new bytes(61), report);
        vm.expectRevert(abi.encodeWithSelector(BullsKeeperReceiver.WrongWorkflowId.selector, bytes32(uint256(1))));
        r.onReport(_metaFor(bytes32(uint256(1)), wfOwner, true), report);
        vm.expectRevert(abi.encodeWithSelector(BullsKeeperReceiver.WrongWorkflowOwner.selector, address(0xdead)));
        r.onReport(_metaFor(id, address(0xdead), true), report);
        // The right workflow gets through, with or without the 2-byte report id after the 62 bytes.
        // A draw under the minimum field is cancelled by round 0.
        r.onReport(_metaFor(id, wfOwner, true), report);
        vm.stopPrank();
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
    }

    function test_onlyTheOwnerSetsTheWorkflowPins() public {
        address stranger = makeAddr("stranger");
        vm.startPrank(stranger);
        vm.expectRevert("Ownable: caller is not the owner");
        r.setExpectedWorkflowOwner(stranger);
        vm.expectRevert("Ownable: caller is not the owner");
        r.setExpectedWorkflowId(keccak256("stranger's workflow"));
        vm.stopPrank();
        assertEq(r.expectedWorkflowOwner(), address(0));
        assertEq(r.expectedWorkflowId(), bytes32(0));
    }

    function test_aSettleIsDueAtTheSlotAndNeedsARoundFromTheMinimumField() public {
        _start();
        uint256 minField = g.MIN_FIELD();
        for (uint256 i; i < minField - 1; i++) _buy(i, 300_000 + i);
        uint256 slot = _slot();
        uint256 snap = vm.snapshotState();
        vm.warp(slot - 1);
        (BullsKeeperReceiver.Action a, , , , ) = r.nextAction();
        assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.NONE), "a second before the slot");
        vm.warp(slot);
        bool need;
        (a, , need, , ) = r.nextAction();
        assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.SETTLE), "at the slot");
        assertFalse(need, "one under the minimum field: a cancellation, no round");
        vm.revertToState(snap);
        _buy(minField - 1, 300_500);
        vm.warp(slot);
        (, , need, , ) = r.nextAction();
        assertTrue(need, "at the minimum field: a settlement, with a round");
    }

    /// @dev A played draw with a ticket still sealed is not reported as a settle until it is
    ///      opened or the opening wait has run; a draw under the minimum field is, since it is
    ///      refunded without a settlement.
    function test_noSettleIsReportedWhileAPlayedDrawHasATicketSealed() public {
        _start();
        uint256 minField = g.MIN_FIELD();
        for (uint256 i; i < minField; i++) _buy(i, 300_000 + i);
        address w = _wallet(minField);
        usdc.mint(w, g.TICKET_PRICE());
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        vm.prank(w);
        uint256 id = g.buyTicket(_ep(), _sealFor(w, 300_500, bytes32(uint256(9))), "", bytes32(0), "");
        uint256 slot = _slot();
        vm.warp(slot);
        (BullsKeeperReceiver.Action a, , , , ) = r.nextAction();
        assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.NONE), "waiting for the opening");
        uint256 snap = vm.snapshotState();
        vm.warp(slot + g.REVEAL_GRACE());
        (a, , , , ) = r.nextAction();
        assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.SETTLE), "the wait has run");
        vm.revertToState(snap);
        _openAs(w, id, 300_500, bytes32(uint256(9)));
        (a, , , , ) = r.nextAction();
        assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.SETTLE), "every ticket open");
    }

    /// @dev A played draw in which no ticket was opened is refunded without a round, so the
    ///      receiver does not ask for one: a silent feed does not hold the refund up.
    function test_aPlayedDrawNobodyOpenedNeedsNoRound() public {
        _start();
        uint256 minField = g.MIN_FIELD();
        for (uint256 i; i < minField; i++) {
            address w = _wallet(i);
            _fund(w, g.TICKET_PRICE());
            vm.prank(w);
            _tbSealed(300_000 + i);
        }
        uint256 ep = g.currentEpoch();
        assertEq(g.revealedIn(ep), 0);
        vm.warp(_slot() + g.REVEAL_GRACE());
        (BullsKeeperReceiver.Action a, , bool need, , ) = r.nextAction();
        assertEq(uint8(a), uint8(SETTLE));
        assertFalse(need, "nothing opened: a refund, no round");
        _send(SETTLE, 0);
        (, BullsTF.Status st, , , , ) = g.epochInfo(ep);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
    }

    /// @dev Free tickets do not count towards the minimum field: 60 paid tickets and 60 free ones
    ///      make a draw that is refunded, so the settle needs no round.
    function test_freeTicketsDoNotCountTowardsTheRoundBeingNeeded() public {
        _start();
        for (uint256 d; d < 11; d++) {
            _fill(100, d);
            _settleAt(P0);
        }
        _fill(60, 99);                              // each qualified buy brings a free ticket
        assertEq(g.freeTicketsIn(g.currentEpoch()), 60);
        _toSlot();
        (BullsKeeperReceiver.Action a, , bool need, , ) = r.nextAction();
        assertEq(uint8(a), uint8(SETTLE));
        assertFalse(need, "60 paid tickets are under the minimum, whatever the free ones");
        uint256 ep = g.currentEpoch();
        _send(SETTLE, 0);
        (, BullsTF.Status st, , , , ) = g.epochInfo(ep);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
    }

    function test_aRefundedDrawsFreeTicketsAreNotQueuedForCrediting() public {
        _start();
        for (uint256 d; d < 11; d++) {
            _fill(100, d);
            _settleAt(P0);
        }
        uint256 first = g.ticketCount() + 1;
        _fill(60, 99);                              // paid and free tickets alternate
        _toSlot();
        _send(SETTLE, 0);
        uint256 guard;
        while (_act() == CREDIT) { _send(CREDIT, 0); require(++guard < 1_000); }
        for (uint256 id = first; id < first + 120; id++) {
            (, , bool settled, uint64 paid) = g.tickets(id);
            if (paid > 0) assertTrue(settled, "a paid ticket is refunded");
            else assertFalse(settled, "a free ticket is passed over: it is owed nothing");
        }
        assertEq(r.creditCursor(), first + 120, "and the cursor moved past them");
        _assertBooks();
    }

    function test_aPinOfZeroLetsAnyMetadataThrough() public {
        _start();
        _fill(10, 0);
        _toSlot();
        _send(SETTLE, 0);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED));
    }

    // ── What is due ───────────────────────────────────────────────────────────

    function test_nothingIsDueBeforeTheGameStartsOrBeforeTheSlot() public {
        assertEq(uint8(_act()), uint8(NONE));
        _start();
        _fill(100, 0);
        assertEq(uint8(_act()), uint8(NONE));
        vm.warp(_slot() - 1);
        assertEq(uint8(_act()), uint8(NONE));
    }

    function test_aFullDrawRunsThroughReportsAndCreditsExactlyTheWinners() public {
        _start();
        _fill(100, 0);
        uint256 credits = _runDraw();
        assertEq(credits, 1, "100 tickets fit one scan");
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN));

        uint256 winners;
        for (uint256 id = 1; id <= 100; id++) {
            (uint256 tier, ) = g.tierOf(id);
            (, , bool settled, ) = g.tickets(id);
            assertEq(settled, tier < 3, "a winner is credited and a loser is passed over");
            if (tier < 3) winners++;
        }
        assertEq(winners, 10, "1 + 3 + 6 winners in a field of 100");
        assertEq(r.creditCursor(), 101);
        assertEq(uint8(_act()), uint8(NONE));
        _assertBooks();
    }

    function test_nextActionReturnsTheGameAndItsFeedWhateverTheAction() public {
        assertEq(r.FEED(), address(g.PRICE_FEED()), "the feed is read from the game at deploy");
        _check(NONE);
        _start();
        for (uint256 i; i < 100; i++) _buy(i, i < 5 ? 300_000 + i : g.MAX_PREDICTION() - i);
        _toSlot();
        _check(SETTLE);
        _send(SETTLE, feed.push(P0, vm.getBlockTimestamp()));
        _check(CONTINUE);
    }

    function _check(BullsKeeperReceiver.Action want) internal view {
        (BullsKeeperReceiver.Action a, , , address game, address feed_) = r.nextAction();
        assertEq(uint8(a), uint8(want));
        assertEq(game, address(g));
        assertEq(feed_, address(feed));
    }

    function test_aSettlementThatNeedsMoreThanOneCallIsCarriedOnByReports() public {
        _start();
        // Five tickets at the price and the rest at the far end of the range: the walk must cross
        // a long empty stretch, so one call does not finish it (as in Game.t.sol).
        for (uint256 i; i < 100; i++) _buy(i, i < 5 ? 300_000 + i : g.MAX_PREDICTION() - i);
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(SETTLE, rid);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.SETTLING));
        uint256 steps;
        while (_act() == CONTINUE) {
            // While a walk is open, nothing else is offered and a credit report is turned away.
            if (steps == 0) {
                vm.prank(fwd);
                vm.expectRevert();
                r.onReport(_meta(), abi.encode(block.chainid, uint8(SETTLE), uint256(rid)));
            }
            _send(CONTINUE, 0);
            steps++;
            require(steps < 5_000, "walk does not finish");
        }
        assertGt(steps, 0, "the walk took more than the first call");
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN));
        assertEq(uint8(_act()), uint8(CREDIT));
        while (_act() == CREDIT) _send(CREDIT, 0);
        for (uint256 id = 1; id <= 100; id++) {
            (uint256 tier, ) = g.tierOf(id);
            (, , bool settled, ) = g.tickets(id);
            assertEq(settled, tier < 3);
        }
        _assertBooks();
    }

    /// @dev A draw that cannot settle (its first round after the slot at the feed's floor) stays
    ///      that way until the stall close. A refused SETTLE credits the earlier draw's winners
    ///      instead, a scan a report, and once nothing is due the refusal stands.
    function test_aRefusedSettleCreditsEarlierWinnersInstead() public {
        _start();
        _fill(100, 0);
        _toSlot();
        uint80 r1 = feed.push(P0, vm.getBlockTimestamp());
        g.settleDraw(r1);
        while (g.phase() == BullsTF.Phase.SETTLING) g.continueSettle();
        uint256 owed = g.prizesOwed();
        assertGt(owed, 0, "draw one's winners are owed and not yet credited");

        _fill(100, 1);
        uint256 slot = _slot();
        vm.warp(slot);
        feed.setBounds(1e8, 1_000_000e8);
        uint80 floorRound = feed.push(1e8, slot);
        vm.warp(slot + 10 minutes);
        assertEq(uint8(_act()), uint8(SETTLE), "the keeper is told to settle");

        vm.expectEmit(address(r));
        emit BullsKeeperReceiver.SettleRefused(floorRound, abi.encodeWithSelector(BullsTF.BadRound.selector));
        _send(SETTLE, floorRound);
        assertEq(r.creditCursor(), 101, "the report credited draw one instead");
        assertLt(g.prizesOwed(), owed);
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN), "draw two still open");

        // Nothing left to credit: the game's refusal is the report's.
        vm.prank(fwd);
        vm.expectRevert(BullsTF.BadRound.selector);
        r.onReport(_meta(), abi.encode(block.chainid, uint8(SETTLE), uint256(floorRound)));
        _assertBooks();
    }

    /// @dev Draw one settled with its winners not yet credited, draw two filled and past its slot.
    function _twoDrawsOneUncredited() internal returns (uint80 rid) {
        _start();
        _fill(100, 0);
        _toSlot();
        g.settleDraw(feed.push(P0, vm.getBlockTimestamp()));
        while (g.phase() == BullsTF.Phase.SETTLING) g.continueSettle();
        _fill(100, 1);
        vm.warp(_slot());
        rid = feed.push(P0, _slot());
        vm.warp(_slot() + 10 minutes);
    }

    function test_creditDueSaysWhetherACreditReportWouldMoveTheCursor() public {
        assertFalse(r.creditDue(), "before the game starts");
        _twoDrawsOneUncredited();
        assertEq(uint8(_act()), uint8(SETTLE), "settling comes first");
        assertTrue(r.creditDue(), "draw one's winners are due meanwhile");
        while (r.creditDue()) _send(CREDIT, 0);
        assertEq(r.creditCursor(), 101);
        vm.prank(fwd);
        vm.expectRevert(BullsKeeperReceiver.NothingToCredit.selector);
        r.onReport(_meta(), abi.encode(block.chainid, uint8(CREDIT), uint256(0)));
    }

    function test_aSettleThatFailsWithNoReasonStandsAndCreditsNothing() public {
        uint80 rid = _twoDrawsOneUncredited();
        // Every refusal of the game's own carries an error. A failure with none (out of gas, say)
        // is not a refusal: the report reverts and the cursor stays.
        vm.mockCallRevert(address(g), abi.encodeWithSelector(BullsTF.settleDraw.selector), "");
        vm.prank(fwd);
        vm.expectRevert(bytes(""));
        r.onReport(_meta(), abi.encode(block.chainid, uint8(SETTLE), uint256(rid)));
        assertEq(r.creditCursor(), 1, "nothing credited");

        // The same failure with a reason is a refusal, and credits instead.
        vm.mockCallRevert(address(g), abi.encodeWithSelector(BullsTF.settleDraw.selector), abi.encodeWithSelector(BullsTF.BadRound.selector));
        _send(SETTLE, rid);
        assertEq(r.creditCursor(), 101, "a refusal credits");
        vm.clearMockedCalls();
    }

    function test_aCancelledDrawIsRefundedThroughReports() public {
        _start();
        _fill(10, 0);
        _toSlot();
        (BullsKeeperReceiver.Action a, , bool need, , ) = r.nextAction();
        assertEq(uint8(a), uint8(SETTLE));
        assertFalse(need, "a draw under the minimum field needs no round");
        _send(SETTLE, 0);
        assertEq(uint8(_act()), uint8(CREDIT));
        _send(CREDIT, 0);
        for (uint256 i; i < 10; i++) {
            (, , , uint256 unclaimed) = _player(i);
            assertEq(unclaimed, 10 * U, "each ticket's price is credited");
        }
        assertEq(uint8(_act()), uint8(NONE));
        _assertBooks();
    }

    function _player(uint256 i) internal view returns (uint32 a, uint32 b, uint32 c, uint256 unclaimed) {
        (a, b, c, , , , unclaimed) = _playerFull(_wallet(i));
    }

    function _playerFull(address w)
        internal
        view
        returns (uint32 lastEpoch, uint32 epochTickets, uint32 drawsPlayed, uint32 t, uint32 lastBucket, bool swept, uint256 unclaimed)
    {
        (lastEpoch, epochTickets, drawsPlayed, t, lastBucket, , swept, , unclaimed) = g.players(w);
    }

    function test_theCreditCursorStopsAtADrawStillOpen() public {
        _start();
        _fill(100, 0);
        _runDraw();
        assertEq(r.creditCursor(), 101);
        // Tickets in the new open draw are not reached.
        for (uint256 i; i < 3; i++) _buy(i, 300_010);
        assertEq(uint8(_act()), uint8(NONE));
        vm.expectRevert(BullsKeeperReceiver.NothingToCredit.selector);
        _send(CREDIT, 0);
        assertEq(r.creditCursor(), 101);
    }

    function test_aLargeFieldTakesSeveralScansInTicketOrder() public {
        _start();
        _fill(250, 0);
        uint256 credits = _runDraw();
        assertEq(credits, 3, "250 tickets take 100 + 100 + 50");
        assertEq(r.creditCursor(), 251);
        for (uint256 id = 1; id <= 250; id++) {
            (uint256 tier, ) = g.tierOf(id);
            (, , bool settled, ) = g.tickets(id);
            assertEq(settled, tier < 3);
        }
        _assertBooks();
    }

    function test_aStrangerCreditingTicketsFirstDoesNotBreakTheCursor() public {
        _start();
        _fill(100, 0);
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(SETTLE, rid);
        while (_act() == CONTINUE) _send(CONTINUE, 0);
        _settleIds(1, 100); // anyone may do this
        // Everything is already credited; the cursor still moves past it.
        assertEq(uint8(_act()), uint8(CREDIT));
        _send(CREDIT, 0);
        assertEq(r.creditCursor(), 101);
        assertEq(uint8(_act()), uint8(NONE));
        _assertBooks();
    }

    // ── A whole season, driven only by reports ────────────────────────────────

    function test_aWholeSeasonRunsOnReportsAlone() public {
        _start();
        for (uint256 d = 1; d <= 30; d++) {
            _fill(100, d);
            _runDraw();
            if (d < 30) assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN));
        }
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        assertEq(uint8(_act()), uint8(NONE));
        assertEq(r.creditCursor(), g.ticketCount() + 1, "past every ticket, free ones included");
        for (uint256 id = 1; id <= 3_000; id++) {
            (uint256 tier, ) = g.tierOf(id);
            (, , bool settled, ) = g.tickets(id);
            assertEq(settled, tier < 3);
        }
        _assertBooks();
    }

    // ── Cost ──────────────────────────────────────────────────────────────────

    /// @dev The worst credit report: every ticket in a scan is a winner. A field of 1,000 has 100
    ///      winners; the first 100 tickets bought are given the winning predictions.
    function test_theWorstCreditReportStaysInsideTheTransactionGasLimit() public {
        _start();
        for (uint256 i; i < 1_000; i++) {
            // The first 100 wallets predict the price (winners, ranked by buying order); the rest
            // are far off.
            _buy(i, i < 100 ? 300_000 : 310_000 + (i % 50));
        }
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(SETTLE, rid);
        while (_act() == CONTINUE) _send(CONTINUE, 0);
        uint256 before_ = gasleft();
        _send(CREDIT, 0);
        uint256 used = before_ - gasleft();
        emit log_named_uint("gas used by a credit report of 100 winners", used);
        assertLt(used, 10_000_000, "inside CRE's transaction limit");
        if (_shipping()) assertLt(used, 6_000_000, "inside the workflow's credit limit");
        for (uint256 id = 1; id <= 100; id++) {
            (, , bool settled, ) = g.tickets(id);
            assertTrue(settled);
        }
    }

    /// @dev A credit report goes through at every gas limit from SCAN_GAS_FLOOR up to the workflow's
    ///      6,000,000, in steps of 100,000: the scan keeps back what crediting each ticket it found
    ///      costs, so it never collects more than it can pay. The fixture is the worst case: 100
    ///      winners in a row, each a wallet never credited before. Each step moves the cursor and
    ///      credits what it passed; below the full scan's cost it stops short.
    function test_aCreditReportGoesThroughAtEveryGasLimit() public {
        _start();
        for (uint256 i; i < 1_000; i++) _buy(i, i < 100 ? 300_000 : 310_000 + (i % 50));
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(SETTLE, rid);
        while (_act() == CONTINUE) _send(CONTINUE, 0);
        uint256 start = r.creditCursor();
        bytes memory rep = abi.encode(block.chainid, uint8(CREDIT), uint256(0));
        bool shortSeen;
        for (uint256 stipend = r.SCAN_GAS_FLOOR(); stipend <= 6_000_000; stipend += 100_000) {
            uint256 snap = vm.snapshotState();
            vm.prank(fwd);
            (bool ok, ) = address(r).call{gas: stipend}(abi.encodeCall(r.onReport, (_meta(), rep)));
            assertTrue(ok, "the report went through");
            uint256 moved = r.creditCursor() - start;
            assertGt(moved, 0, "the cursor moved");
            if (moved < r.CREDIT_SCAN()) shortSeen = true;
            for (uint256 id = start; id < r.creditCursor(); id++) {
                (, , bool settled, ) = g.tickets(id);
                assertTrue(settled, "what it passed was credited");
            }
            vm.revertToState(snap);
        }
        assertTrue(shortSeen, "low limits stop short of a full scan");
    }

    /// @dev The same sweep for a refunded draw: one wallet short of the minimum field, each owed
    ///      its ticket back and never credited before.
    function test_aRefundReportGoesThroughAtEveryGasLimit() public {
        _start();
        uint256 n = g.MIN_FIELD() - 1;
        for (uint256 i; i < n; i++) _buy(i, 300_000 + i);
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(SETTLE, rid);
        while (_act() == CONTINUE) _send(CONTINUE, 0);
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.REFUNDED), "under the minimum field: refunded");
        uint256 start = r.creditCursor();
        bytes memory rep = abi.encode(block.chainid, uint8(CREDIT), uint256(0));
        for (uint256 stipend = r.SCAN_GAS_FLOOR(); stipend <= 6_000_000; stipend += 100_000) {
            uint256 snap = vm.snapshotState();
            vm.prank(fwd);
            (bool ok, ) = address(r).call{gas: stipend}(abi.encodeCall(r.onReport, (_meta(), rep)));
            assertTrue(ok, "the report went through");
            assertGt(r.creditCursor() - start, 0, "the cursor moved");
            vm.revertToState(snap);
        }
    }

    /// @dev A credit report that starts below SCAN_GAS_FLOOR still credits one ticket before the
    ///      floor stops it, so the cursor cannot stall on a report sent short of gas.
    function test_aCreditReportBelowTheFloorStillCreditsOneTicket() public {
        _start();
        for (uint256 i; i < 300; i++) _buy(i, i < 100 ? 300_000 : 310_000 + (i % 50));
        _toSlot();
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(SETTLE, rid);
        while (_act() == CONTINUE) _send(CONTINUE, 0);
        uint256 start = r.creditCursor();
        bytes memory rep = abi.encode(block.chainid, uint8(CREDIT), uint256(0));
        bool ok;
        uint256 stipend = 40_000;
        while (!ok) {
            stipend += 20_000;
            require(stipend < 6_000_000, "never went through");
            vm.prank(fwd);
            (ok, ) = address(r).call{gas: stipend}(abi.encodeCall(r.onReport, (_meta(), rep)));
        }
        emit log_named_uint("least gas", stipend);
        emit log_named_uint("moved", r.creditCursor() - start);
        assertLt(stipend, r.SCAN_GAS_FLOOR(), "it goes through below the floor");
        assertEq(r.creditCursor() - start, 1, "one ticket, then the floor");
        (, , bool settled, ) = g.tickets(start);
        assertTrue(settled, "and it was credited");
    }

    // ── Reports cannot unbalance the books ────────────────────────────────────

    function testFuzz_anyReportInAnyStateLeavesTheBooksBalanced(
        uint8 which, uint256 arg, uint8 extra, bool late
    ) public {
        _start();
        _fill(100 + (extra % 20), extra);
        if (late) _toSlot();
        uint80 rid = late ? feed.push(P0, vm.getBlockTimestamp()) : 0;
        for (uint256 k; k < 6; k++) {
            uint8 a = uint8((uint256(which) + k) % 5);
            uint256 x = (k % 2 == 0 && late) ? uint256(rid) : arg;
            vm.prank(fwd);
            try r.onReport(_meta(), abi.encode(block.chainid, a, x)) {} catch {}
        }
        _assertBooks();
    }
}
