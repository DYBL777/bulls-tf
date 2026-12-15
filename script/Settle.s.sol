// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {BullsTF} from "../src/BullsTF.sol";

/**
 * @notice The keeper's three jobs, for anyone to run. Nothing here needs a privileged key: every
 *         call it makes is open to any address.
 *
 *         SETTLE. Settles the open draw once its slot has passed, or cancels it if it is under
 *         the minimum field, and carries the walk to the end.
 *
 *         SETTLE WITH A ROUND. Settles with a round id chosen by hand, for the case the search
 *         cannot handle: a feed upgrade between the slot and the settlement, where the first round
 *         at or after the slot sits in the previous phase of the feed's proxy (OPERATIONS.md).
 *
 *         CREDIT. Credits the winning tickets and refunds among a range of ticket ids, skipping
 *         losing tickets, whose crediting would pay nothing.
 *
 *         Reads GAME from the environment. cre/ holds a Chainlink CRE workflow that makes the same
 *         calls on a schedule.
 */
contract Settle is Script {
    // Tickets credited per transaction: about 3.1 million gas at 200 (GAS.md has 100 at
    // 1,542,752), well inside a block.
    uint256 internal constant CREDIT_BATCH = 200;
    // A bound on the script's settlement loop, above the 179 calls a 500,000-ticket field took and
    // the about 365 estimated at the contract's ceiling (GAS.md).
    uint256 internal constant MAX_WALK_CALLS = 1_000;
    // A bound on the search back from the latest round: about one round a minute across the 14
    // days a full draw can wait for settlement. Past it, find the round by hand and use
    // settleWith.
    uint256 internal constant MAX_ROUNDS_BACK = 20_000;

    function _game() internal view returns (BullsTF) { return BullsTF(vm.envAddress("GAME")); }

    /// @notice The first round of `feed` published at or after `slot`, found by walking back from
    ///         the latest round. Zero if the feed has nothing at or after the slot yet; reverts if
    ///         the search passes MAX_ROUNDS_BACK rounds.
    function firstRoundAtOrAfter(AggregatorV3Interface feed, uint256 slot) public view returns (uint80 id) {
        (uint80 latest, , , uint256 at, ) = feed.latestRoundData();
        if (at < slot) return 0;
        id = latest;
        for (uint256 i; i < MAX_ROUNDS_BACK; i++) {
            try feed.getRoundData(id - 1) returns (uint80, int256, uint256, uint256 prevAt, uint80) {
                if (prevAt == 0 || prevAt < slot) return id;
                id = id - 1;
            } catch {
                // The start of a proxy phase: this round is the first that can be shown.
                return id;
            }
        }
        revert("Settle: no round found within the search bound; use settleWith");
    }

    /// @notice Logs why there is nothing to settle, and returns true, before the start or after
    ///         the end of the season.
    function _idle(BullsTF g) internal view returns (bool) {
        BullsTF.Phase ph = g.phase();
        if (ph == BullsTF.Phase.PREGAME) { console.log("The game has not started"); return true; }
        if (ph == BullsTF.Phase.ENDED) { console.log("The game has ended"); return true; }
        return false;
    }

    function settle() external {
        BullsTF g = _game();
        if (_idle(g)) return;
        if (g.phase() == BullsTF.Phase.OPEN) {
            uint256 ep = g.currentEpoch();
            (, , uint256 slot, uint256 all, , ) = g.epochInfo(ep);
            uint256 n = all - g.freeTicketsIn(ep);   // free tickets do not count towards the minimum
            if (block.timestamp < slot) {
                console.log("Not yet: the slot is", slot);
                return;
            }
            uint80 id;
            // A draw nobody opened a ticket in is cancelled without a round, like one under the
            // minimum field; a played draw waits for its sealed tickets to be opened, or for the
            // grace to run, and then needs the first round at or after its slot.
            uint256 opened = g.revealedIn(ep);
            bool played = n >= g.MIN_FIELD();
            if (played && opened < all && block.timestamp < slot + g.REVEAL_GRACE()) {
                console.log("Waiting for the picks to be opened, until", slot + g.REVEAL_GRACE());
                return;
            }
            if (played && opened > 0) {
                id = firstRoundAtOrAfter(g.PRICE_FEED(), slot);
                if (id == 0) {
                    console.log("The feed has no round at or after the slot yet");
                    return;
                }
            }
            vm.broadcast();
            g.settleDraw(id);
        }
        for (uint256 i; i < MAX_WALK_CALLS && g.phase() == BullsTF.Phase.SETTLING; i++) {
            vm.broadcast();
            g.continueSettle();
        }
    }

    function settleWith(uint80 roundId) external {
        BullsTF g = _game();
        if (_idle(g)) return;
        if (g.phase() == BullsTF.Phase.OPEN) {
            vm.broadcast();
            g.settleDraw(roundId);
        }
        for (uint256 i; i < MAX_WALK_CALLS && g.phase() == BullsTF.Phase.SETTLING; i++) {
            vm.broadcast();
            g.continueSettle();
        }
    }

    function credit(uint256 from, uint256 to) external {
        BullsTF g = _game();
        uint256[] memory batch = new uint256[](CREDIT_BATCH);
        uint256 k;
        for (uint256 id = from; id <= to; id++) {
            (, uint32 epoch, bool settled, uint64 paid) = g.tickets(id);
            if (settled) continue;
            (, BullsTF.Status st, , , , ) = g.epochInfo(epoch);
            bool due;
            if (st == BullsTF.Status.REFUNDED) due = paid > 0; // a free ticket is owed nothing back
            else if (st == BullsTF.Status.RESOLVED) { (uint256 tier,) = g.tierOf(id); due = tier < 3; }
            if (!due) continue;
            batch[k++] = id;
            if (k == CREDIT_BATCH) {
                uint256[] memory ids = new uint256[](k);
                for (uint256 j; j < k; j++) ids[j] = batch[j];
                vm.broadcast();
                g.settleTickets(ids);
                k = 0;
            }
        }
        if (k > 0) {
            uint256[] memory ids = new uint256[](k);
            for (uint256 j; j < k; j++) ids[j] = batch[j];
            vm.broadcast();
            g.settleTickets(ids);
        }
    }
}
