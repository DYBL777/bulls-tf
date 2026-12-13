// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Ownable2Step} from "@openzeppelin/contracts/access/Ownable2Step.sol";
import {IERC165} from "@openzeppelin/contracts/utils/introspection/IERC165.sol";
import {IReceiver} from "@chainlink/contracts/src/v0.8/keystone/interfaces/IReceiver.sol";
import {BullsTF} from "../../src/BullsTF.sol";

/**
 * @notice Lets a Chainlink Runtime Environment (CRE) workflow run a BullsTF season. A workflow
 *         cannot call a contract's functions directly: it sends a signed report to Chainlink's
 *         forwarder, which hands it to a receiver. This is the receiver for one game.
 *
 *         THREE JOBS, all of which BullsTF already leaves open to any address:
 *
 *         SETTLE.   Settles the open draw on a feed round the workflow names, once its slot has
 *                   passed (round 0 for a draw below the minimum field, or a played draw in which
 *                   no ticket was opened: both are refunded).
 *         CONTINUE. Carries on a settlement walk that did not finish in one call.
 *         CREDIT.   Credits the winning tickets and the refunds of finished draws, in ticket
 *                   order, a scan of CREDIT_SCAN tickets at a time. Losing tickets are passed
 *                   over, as crediting them would pay nothing.
 *
 *         `nextAction` tells the workflow which job is due, so the workflow holds no rules of its
 *         own beyond finding the feed round. The receiver holds no funds and has no say in a
 *         prize, a winner or a setting: a wrong or repeated report makes a call that any stranger
 *         could make, and the game rejects it if it is out of turn.
 *
 * @dev    WHO MAY SEND. Only `forwarder`. Chainlink's simulator and its deployed network use
 *         different forwarder addresses, so the owner can change it (never to zero). The owner may
 *         also pin the workflow's owner and ID, read from the report metadata; leave both unset
 *         while simulating, because the simulator's forwarder sends no workflow metadata. Set the
 *         ID once the workflow is deployed: Chainlink recommends a workflow ID check in production,
 *         and with both pins unset any workflow on a shared forwarder can send reports here.
 *
 *         A REFUSED SETTLE CREDITS INSTEAD. A draw whose round the game refuses (a round at the
 *         feed's bounds, a sequencer that is down) can stay unsettleable until the stall timeout.
 *         The shipped workflow tries the settle as a read before sending it, so this covers a
 *         state that changes between that trial and the transaction. Rather than spend every
 *         report on it, a refused SETTLE credits earlier draws' winners when any are due, and
 *         says so in SettleRefused; with nothing to credit, the refusal stands and the report
 *         reverts. A failure with no reason (out of gas, say) is not a
 *         refusal by the game, and stands as it is.
 *
 *         NO REPLAY GUARD, ON PURPOSE. A report carries the chain id, so one chain's report is not
 *         accepted on another. Within a chain a repeated report, including one that failed and is
 *         sent again later, only repeats an open call: SETTLE and CONTINUE are refused in the
 *         wrong phase (a refused SETTLE credits, as above), and CREDIT moves a cursor that only
 *         goes forward. Chainlink's guide to writing data onchain suggests the cron's scheduled
 *         time in each report as well as the chain; the time is left out for the reason above.
 *         Nor does a report name this receiver: the forwarder's signatures do not cover the
 *         receiver it delivers to, so a report can reach another receiver of the same format,
 *         where its call is still one any address could make. Pin the workflow ID so that other
 *         workflows' reports are refused.
 *
 *         CREDIT IS A CURSOR, NOT A SEARCH. Tickets are numbered in the order they were bought, and
 *         one draw is open at a time, so the tickets of finished draws are a prefix. The cursor
 *         stops at the first ticket of a draw that has not finished. A winner the cursor has not
 *         reached can still be credited by anyone calling `settleTickets` on the game.
 */
contract BullsKeeperReceiver is IReceiver, IERC165, Ownable2Step {
    enum Action { NONE, SETTLE, CONTINUE, CREDIT }

    /// @notice Tickets looked at in one CREDIT report, at most.
    uint256 public constant CREDIT_SCAN = 100;
    /// @notice Gas the scan keeps back for the credit call itself, beside CREDIT_GAS_EACH for every
    ///         ticket found. The scan stops early when less than SCAN_GAS_FLOOR plus
    ///         CREDIT_GAS_EACH per ticket found is left, so a report credits what it found and the
    ///         cursor still moves.
    uint256 public constant SCAN_GAS_FLOOR = 300_000;
    /// @notice Gas kept back for crediting each ticket the scan has found. Crediting a winner whose
    ///         wallet has never been credited costs the most (its balance slot goes from zero),
    ///         about 31,000 in our measurements.
    uint256 public constant CREDIT_GAS_EACH = 40_000;

    BullsTF public immutable GAME;
    /// @notice The game's price feed, read from the game when this receiver is deployed (the
    ///         game's feed is fixed for its life).
    address public immutable FEED;

    address public forwarder;
    /// @notice When set, only reports from workflows owned by this address are accepted.
    address public expectedWorkflowOwner;
    /// @notice When set, only reports from this workflow ID are accepted.
    bytes32 public expectedWorkflowId;
    /// @notice The next ticket id to look at when crediting.
    uint256 public creditCursor = 1;

    event ForwarderSet(address indexed forwarder);
    event ExpectedWorkflowOwnerSet(address indexed workflowOwner);
    event ExpectedWorkflowIdSet(bytes32 indexed workflowId);
    event ActionRun(Action indexed action, uint256 arg);
    /// @notice A SETTLE the game refused, with its reason; the report credited instead.
    event SettleRefused(uint80 roundId, bytes reason);

    error InvalidAddress();
    error NotForwarder(address sender);
    error WrongWorkflowOwner(address received);
    error WrongWorkflowId(bytes32 received);
    error ShortMetadata();
    error WrongChain(uint256 received);
    error BadReport();
    error NothingToCredit();
    error RenounceDisabled();

    constructor(BullsTF game, address forwarder_) {
        if (address(game) == address(0) || address(game).code.length == 0) revert InvalidAddress();
        if (forwarder_ == address(0)) revert InvalidAddress();
        GAME = game;
        FEED = address(game.PRICE_FEED());
        forwarder = forwarder_;
        emit ForwarderSet(forwarder_);
    }

    // ── Owner ─────────────────────────────────────────────────────────────────

    /// @notice Changes the one address allowed to send reports. Never zero.
    function setForwarder(address forwarder_) external onlyOwner {
        if (forwarder_ == address(0)) revert InvalidAddress();
        forwarder = forwarder_;
        emit ForwarderSet(forwarder_);
    }

    /// @notice Pins reports to workflows owned by `workflowOwner`; zero removes the check.
    function setExpectedWorkflowOwner(address workflowOwner) external onlyOwner {
        expectedWorkflowOwner = workflowOwner;
        emit ExpectedWorkflowOwnerSet(workflowOwner);
    }

    /// @notice Pins reports to one workflow ID; zero removes the check.
    function setExpectedWorkflowId(bytes32 workflowId) external onlyOwner {
        expectedWorkflowId = workflowId;
        emit ExpectedWorkflowIdSet(workflowId);
    }

    function renounceOwnership() public view override onlyOwner { revert RenounceDisabled(); }

    // ── Reports in ────────────────────────────────────────────────────────────

    /// @notice Called by the forwarder with a workflow's report.
    /// @param metadata Workflow identity: ID (32 bytes), name (10), owner (20), and on Chainlink's
    ///        deployed forwarder a 2-byte report id after those.
    /// @param report abi.encode(chainId, action, arg): `arg` is the feed round id for SETTLE and
    ///        is ignored for the other two.
    function onReport(bytes calldata metadata, bytes calldata report) external override {
        if (msg.sender != forwarder) revert NotForwarder(msg.sender);
        _checkWorkflow(metadata);

        (uint256 chainId, uint8 raw, uint256 arg) = abi.decode(report, (uint256, uint8, uint256));
        if (chainId != block.chainid) revert WrongChain(chainId);
        if (raw == 0 || raw > uint8(Action.CREDIT)) revert BadReport();
        Action action = Action(raw);

        if (action == Action.SETTLE) {
            if (arg > type(uint80).max) revert BadReport();
            try GAME.settleDraw(uint80(arg)) {}
            catch (bytes memory reason) {
                // The game's own refusals carry an error; an empty reason is something else (out
                // of gas, say), so it stands rather than being logged as a refusal.
                if (reason.length == 0 || !_credit()) {
                    assembly ("memory-safe") { revert(add(reason, 32), mload(reason)) }
                }
                emit SettleRefused(uint80(arg), reason);
                emit ActionRun(Action.CREDIT, 0);
                return;
            }
        } else if (action == Action.CONTINUE) {
            GAME.continueSettle();
        } else {
            if (!_credit()) revert NothingToCredit();
        }
        emit ActionRun(action, arg);
    }

    function _checkWorkflow(bytes calldata metadata) internal view {
        bytes32 wantId = expectedWorkflowId;
        address wantOwner = expectedWorkflowOwner;
        if (wantId == bytes32(0) && wantOwner == address(0)) return;
        // Longer than 62 bytes is fine: the deployed forwarder appends a 2-byte report id.
        if (metadata.length < 62) revert ShortMetadata();
        if (wantId != bytes32(0)) {
            bytes32 id = bytes32(metadata[0:32]);
            if (id != wantId) revert WrongWorkflowId(id);
        }
        if (wantOwner != address(0)) {
            address o = address(bytes20(metadata[42:62]));
            if (o != wantOwner) revert WrongWorkflowOwner(o);
        }
    }

    /// @dev Credits the next scan of finished tickets; false, changing nothing, if none is due.
    function _credit() internal returns (bool) {
        (uint256[] memory ids, uint256 n, uint256 end) = _scan();
        if (end == creditCursor) return false;
        creditCursor = end;
        if (n > 0) {
            // Cut the array to the tickets found.
            assembly ("memory-safe") { mstore(ids, n) }
            GAME.settleTickets(ids);
        }
        return true;
    }

    // ── What is due ───────────────────────────────────────────────────────────

    /// @notice The job due now, for a workflow to read. Settling and carrying a walk on come
    ///         before crediting, which only moves money already owed.
    /// @return action  What to send; NONE if there is nothing to do.
    /// @return slot    For SETTLE, the open draw's slot: the round to name is the first at or after it.
    /// @return needsRound For SETTLE, whether a round is needed (false for a draw below the
    ///         minimum field, or one in which no ticket was opened: both are refunded and take
    ///         round 0).
    /// @return game    The game, whatever the action. Returned so a workflow learns it in this
    ///         one read rather than spending reads of its own (CRE allows 15 a run).
    /// @return feed    The game's price feed, for the same reason.
    function nextAction()
        external
        view
        returns (Action action, uint256 slot, bool needsRound, address game, address feed)
    {
        game = address(GAME);
        feed = FEED;
        BullsTF.Phase ph = GAME.phase();
        if (ph == BullsTF.Phase.SETTLING) return (Action.CONTINUE, 0, false, game, feed);
        if (ph == BullsTF.Phase.OPEN) {
            uint256 all;
            uint256 epoch = GAME.currentEpoch();
            (, , slot, all, , ) = GAME.epochInfo(epoch);
            // Free tickets do not count towards the minimum field: under it, the draw is refunded
            // and needs no round.
            uint256 n = all - GAME.freeTicketsIn(epoch);
            bool played = n >= GAME.MIN_FIELD();
            // A played draw with tickets still sealed waits for them to be opened, or for the
            // opening wait to run: the game refuses a settlement before then, so none is reported.
            bool waiting = played && GAME.revealedIn(epoch) < all
                && block.timestamp < slot + GAME.REVEAL_GRACE();
            if (block.timestamp >= slot && !waiting) {
                return (Action.SETTLE, slot, played && GAME.revealedIn(epoch) > 0, game, feed);
            }
        }
        if ((ph == BullsTF.Phase.OPEN || ph == BullsTF.Phase.ENDED) && creditDue()) {
            return (Action.CREDIT, 0, false, game, feed);
        }
        return (Action.NONE, 0, false, game, feed);
    }

    /// @notice Whether a CREDIT report would move the cursor now. The workflow reads it when a
    ///         SETTLE is due but it cannot name a round yet, so winners are credited meanwhile.
    function creditDue() public view returns (bool) {
        (, , uint256 end) = _scan();
        return end > creditCursor;
    }

    /// @dev Looks at up to CREDIT_SCAN tickets from the cursor: stops at a ticket that does not
    ///      exist or whose draw has not finished, collects the tickets that are owed something
    ///      and not yet credited, and returns where the cursor would move to.
    function _scan() internal view returns (uint256[] memory ids, uint256 n, uint256 end) {
        ids = new uint256[](CREDIT_SCAN);
        end = creditCursor;
        for (uint256 i; i < CREDIT_SCAN; i++) {
            if (i > 0 && gasleft() < SCAN_GAS_FLOOR + n * CREDIT_GAS_EACH) break;
            (address owner_, uint32 epoch, bool settled, uint64 paid) = GAME.tickets(end);
            if (owner_ == address(0)) break;
            (, BullsTF.Status st, , , , ) = GAME.epochInfo(epoch);
            if (st != BullsTF.Status.RESOLVED && st != BullsTF.Status.REFUNDED) break;
            if (!settled) {
                if (st == BullsTF.Status.REFUNDED) {
                    if (paid > 0) ids[n++] = end; // a free ticket is owed nothing back
                } else {
                    (uint256 tier, ) = GAME.tierOf(end);
                    if (tier < 3) ids[n++] = end;
                }
            }
            end++;
        }
    }

    // ── ERC-165 ───────────────────────────────────────────────────────────────

    /// @notice The forwarder asks this before sending a report.
    function supportsInterface(bytes4 interfaceId) external pure override returns (bool) {
        return interfaceId == type(IReceiver).interfaceId || interfaceId == type(IERC165).interfaceId;
    }
}
