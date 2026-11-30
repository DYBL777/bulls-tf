# SPDX-License-Identifier: MIT
"""
Mutation check for src/BullsTF.sol, and for the keeper's crediting rules in
cre/contracts/BullsKeeperReceiver.sol and script/Settle.s.sol (a mutant with a fourth field names
its file). Each mutant changes one rule; the suite must fail on it. A mutant the suite survives is either a gap in the tests or a change that does not
alter behaviour (an equivalent mutant); each survivor is printed with its number.

Run from the repository root: python3 tools/mutate.py [workers] [mutant numbers...]
Needs forge on PATH. Each mutant is built and tested in its own copy of the tree, from scratch
(--force). The verdict is read from the test results, not forge's exit code: on forge 1.8.1,
--fail-fast was seen to report success with a test failing, so it is not used. Survivors of the
fast suites are run again against the invariant campaign.

The compiler can use about 3 GB per run, so the default is one worker; two at once were stopped
for lack of memory on an 8 GB machine, and such a run is reported as an error, not a kill. In our
runs a mutant took several minutes to build and test; the slowest took about 41 minutes.
"""
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src", "BullsTF.sol")

M = [
    ("picks close one second late", "if (block.timestamp >= uint256(e.slot) - PICK_CUTOFF) revert PicksClosed();\n        // A GAME NOBODY",
     "if (block.timestamp > uint256(e.slot) - PICK_CUTOFF) revert PicksClosed();\n        // A GAME NOBODY"),
    ("buy halt one second early", "block.timestamp > lastCompletedAt + BUY_HALT_AFTER) revert GameStalled();\n        if (e.tickets >= MAX_FIELD)",
     "block.timestamp >= lastCompletedAt + BUY_HALT_AFTER) revert GameStalled();\n        if (e.tickets >= MAX_FIELD)"),
    ("buy halt removed", "if (totalTicketsSold > 0 && block.timestamp > lastCompletedAt + BUY_HALT_AFTER) revert GameStalled();\n        if (e.tickets >= MAX_FIELD)",
     "if (e.tickets >= MAX_FIELD)"),
    ("field cap off by one", "if (e.tickets >= MAX_FIELD) revert FieldFull();", "if (e.tickets > MAX_FIELD) revert FieldFull();"),
    ("ceiling excluded", "prediction > MAX_PREDICTION) revert BadPrediction();\n\n        if (p.lastEpoch",
     "prediction >= MAX_PREDICTION) revert BadPrediction();\n\n        if (p.lastEpoch"),
    ("refunded draw still counts as played", "                p.drawsPlayed -= 1;\n                p.tickets -= p.epochTickets;",
     "                p.tickets -= p.epochTickets;"),
    ("refunded tickets still count for the sweep", "                p.drawsPlayed -= 1;\n                p.tickets -= p.epochTickets;",
     "                p.drawsPlayed -= 1;"),
    ("wallet cap off by one", "if (p.epochTickets >= MAX_TICKETS_PER_WALLET) revert WalletLimit();",
     "if (p.epochTickets > MAX_TICKETS_PER_WALLET) revert WalletLimit();"),
    ("price counts this draw as played", "uint256 price = _priceFor(p.drawsPlayed - 1);", "uint256 price = _priceFor(p.drawsPlayed);"),
    ("quote forgets this draw", "if (p.lastEpoch == currentEpoch && played > 0) played -= 1;\n        else if",
     "if (p.lastEpoch == currentEpoch && played > 0) played -= 0;\n        else if"),
    ("quote forgets a refunded draw", "else if (p.lastEpoch != 0 && epochs[p.lastEpoch].status == Status.REFUNDED) played -= 1;",
     "else if (p.lastEpoch != 0 && epochs[p.lastEpoch].status == Status.REFUNDED) played -= 0;"),
    ("late price a draw late", "if (currentDraw * 100 >= TOTAL_DRAWS * LATE_FROM_PCT", "if (currentDraw * 100 > TOTAL_DRAWS * LATE_FROM_PCT"),
    ("late threshold inclusive", "played * BPS < TOTAL_DRAWS * LATE_BELOW_BPS", "played * BPS <= TOTAL_DRAWS * LATE_BELOW_BPS"),
    ("winnings check inclusive", "if (p.unclaimed < price) revert InsufficientBalance();", "if (p.unclaimed <= price) revert InsufficientBalance();"),
    ("minimum field off by one", "if (paid < MIN_FIELD) {", "if (paid <= MIN_FIELD) {"),
    ("income ignores the treasury", "uint256 income = (paid * TICKET_PRICE * (BPS - TREASURY_BPS)) / BPS;", "uint256 income = paid * TICKET_PRICE;"),
    ("anchor not scaled by the field", "anchor = (anchor * paid) / lastFieldSize;", "anchor = anchor;"),
    ("no closing draw", "bool closing = draw >= TOTAL_DRAWS;", "bool closing = draw > TOTAL_DRAWS;"),
    ("closing split not respread", "uint256 base = closing ? BPS - RESEED_BPS : BPS;", "uint256 base = BPS;"),
    ("closing draw withholds the reseed", "uint256 reseed = closing ? 0 : (amount * RESEED_BPS) / BPS;", "uint256 reseed = (amount * RESEED_BPS) / BPS;"),
    ("prizes not recorded as owed", "        prizesOwed += owed;\n        e.price", "        e.price"),
    ("pot keeps the prizes", "        prizePot -= owed;\n", "\n"),
    ("cross-price tie goes above", "if (dDist <= uDist) {", "if (dDist < uDist) {"),
    ("boundary placed one bucket late", "while (w.next < 3 && w.placed + cnt >= k[w.next]) {", "while (w.next < 3 && w.placed + cnt > k[w.next]) {"),
    ("boundary position off by one", "e.bPos[w.next] = uint32(_positionOfRank(epochId, b, k[w.next] - w.placed));",
     "e.bPos[w.next] = uint32(_positionOfRank(epochId, b, k[w.next] - w.placed + 1));"),
    ("boundary ignores vacated positions", "e.bPos[w.next] = uint32(_positionOfRank(epochId, b, k[w.next] - w.placed));",
     "e.bPos[w.next] = uint32(k[w.next] - w.placed);"),
    ("placed count not advanced", "            w.placed += uint32(cnt);\n", "\n"),
    ("down scan excludes its own bucket", "& (bit == 255 ? type(uint256).max : (uint256(1) << (bit + 1)) - 1);",
     "& (bit == 255 ? type(uint256).max : (uint256(1) << bit) - 1);"),
    ("down summary includes the current word", "& ((uint256(1) << (word & 255)) - 1);", "& ((uint256(1) << ((word & 255) + 1)) - 1);"),
    ("down skip lands one range low", "else w.down = (sw << 16) - 1;", "else w.down = ((sw - 1) << 16) - 1;"),
    ("up skip jumps two ranges", "w.up = (sw + 1) << 16;", "w.up = (sw + 2) << 16;"),
    ("up scan starts one bucket high", "uint256 bits = bitmap[epochId][word] & (type(uint256).max << (cur & 255));",
     "uint256 bits = bitmap[epochId][word] & (type(uint256).max << ((cur & 255) + 1));"),
    ("summary never written", "if (word == 0) summary[epochId][wIdx >> 8] |= uint256(1) << (wIdx & 255);", ""),
    ("walk starts above the ceiling", "down: at > MAX_PREDICTION ? MAX_PREDICTION : at,", "down: at,"),
    ("stall clock not reset on resolve", "        lastCompletedAt = block.timestamp;\n        openPaid = 0;", "        openPaid = 0;"),
    ("treasury not released", "treasuryBalance += released;", "treasuryBalance += 0;"),
    ("ending dust not owed", "beneficiaryOwed += left;\n            phase = Phase.ENDED;", "phase = Phase.ENDED;"),
    ("refund takes the escrow from the pot", "prizePot -= paid - escrow;", "prizePot -= paid - escrow / 2;"),
    ("tier boundary position exclusive", "? t.pos <= e.bPos[i]", "? t.pos < e.bPos[i]"),
    ("equal-distance tie goes above in tierOf", "        return a < b;\n    }", "        return a > b;\n    }"),
    ("nearer inverted", "if (da != db) return da < db;", "if (da != db) return da > db;"),
    ("a ticket settles twice", "if (t.settled || t.owner == address(0)) continue;", "if (t.owner == address(0)) continue;"),
    ("refund at the ticket price, not what was paid", "amount = t.paid;", "amount = TICKET_PRICE;"),
    ("sweep counts the stalled draw", "if (p.lastEpoch != 0 && epochs[p.lastEpoch].status != Status.RESOLVED) count -= p.epochTickets;", ""),
    ("sweep claimable twice", "if (p.sweepClaimed) revert AlreadyClaimed();", ""),
    ("draw's own timeout ignored", "&& block.timestamp < uint256(e.slot) + STALL_TIMEOUT) {",
     "&& block.timestamp < uint256(e.slot)) {"),
    ("guard misses a field at the minimum", "if (e.tickets - e.free >= MIN_FIELD && block.timestamp", "if (e.tickets - e.free > MIN_FIELD && block.timestamp"),
    ("stall timeout one second early", "if (block.timestamp < lastCompletedAt + STALL_TIMEOUT) revert TooEarly();",
     "if (block.timestamp <= lastCompletedAt + STALL_TIMEOUT - 1 - 1) revert TooEarly();"),
    ("sweep rate rounds up", "sweepRate = left / sold;", "sweepRate = left / sold + 1;"),
    ("short residue clears the debt", "beneficiaryOwed = amount >= beneficiaryOwed ? 0 : beneficiaryOwed - amount;", "beneficiaryOwed = 0;"),
    ("pinned: a round before the slot accepted", "if (updatedAt > block.timestamp || updatedAt < slot) return 0;", "if (updatedAt > block.timestamp) return 0;"),
    ("pinned: a later round accepted", "if (prevAt >= slot) return 0;", "if (prevAt > slot) return 0;"),
    ("pinned: window inclusive of one second more", "if (!provedFirst && updatedAt > slot + PINNED_ROUND_TOLERANCE) return 0;",
     "if (!provedFirst && updatedAt > slot + PINNED_ROUND_TOLERANCE + 1) return 0;"),
    ("pinned: min bound ignored", "if (ok && answer <= bound) return 0;\n            (ok, bound)", "(ok, bound)"),
    ("answer too large accepted", "if (price == 0 || price > type(uint128).max) revert BadRound();", "if (price == 0) revert BadRound();"),
    ("sequencer grace one second short", "|| block.timestamp - startedAt < SEQUENCER_GRACE) revert SequencerNotReady();",
     "|| block.timestamp - startedAt < SEQUENCER_GRACE - 1) revert SequencerNotReady();"),
    ("sequencer down ignored", "if (answer != 0 || startedAt == 0", "if (startedAt == 0"),
    ("tier counts unchecked at the minimum field", "if (minField * e.t2WinBps < BPS || minField * e.t3WinBps < BPS) revert BadSetting();", ""),
    ("stall timeout bound inclusive", "if (t.stallTimeout <= 3 * t.drawInterval) revert BadSetting();", "if (t.stallTimeout < 3 * t.drawInterval) revert BadSetting();"),
    ("schedule rounds down", "uint256 k = (earliest - scheduleAnchor + DRAW_INTERVAL - 1) / DRAW_INTERVAL;", "uint256 k = (earliest - scheduleAnchor) / DRAW_INTERVAL;"),
    ("first slot window exclusive", "if (firstSlot < block.timestamp + PICK_CUTOFF + MIN_PICK_WINDOW) revert TooEarly();",
     "if (firstSlot <= block.timestamp + PICK_CUTOFF + MIN_PICK_WINDOW) revert TooEarly();"),
    ("treasury withdrawal of the whole balance refused", "if (amount == 0 || amount > treasuryBalance) revert InsufficientBalance();",
     "if (amount == 0 || amount >= treasuryBalance) revert InsufficientBalance();"),
    ("tier two count rounds down", "uint256 k2 = (n * (T1_WIN_BPS + T2_WIN_BPS) + BPS - 1) / BPS;", "uint256 k2 = (n * (T1_WIN_BPS + T2_WIN_BPS)) / BPS;"),
    ("winner share cap off by one", "e.t2WinBps + e.t3WinBps > 1_000) revert BadSetting();",
     "e.t2WinBps + e.t3WinBps > 1_001) revert BadSetting();"),
    ("full-draw guard only after the slot", "if (e.tickets - e.free >= MIN_FIELD && block.timestamp < uint256(e.slot) + STALL_TIMEOUT) {",
     "if (block.timestamp >= e.slot && e.tickets - e.free >= MIN_FIELD && block.timestamp < uint256(e.slot) + STALL_TIMEOUT) {"),
    ("pinned: max bound ignored", "if (ok && bound > 0 && answer >= bound) return 0;", ""),
    ("sweep with no resolved tickets allowed", "        if (count == 0) revert NothingToClaim();\n        p.sweepClaimed = true;",
     "        p.sweepClaimed = true;"),
    ("sales stop allowed inside a buying window", "if (t.buyHaltAfter < t.drawInterval + t.minPickWindow ||",
     "if (t.buyHaltAfter < t.drawInterval ||"),
    ("late bound unchecked", "if (uint256(e.lateBelowBps) * totalDraws > (firstLate - 1) * BPS) revert BadSetting();", ""),
    ("stall clock starts at the start, not before the first slot", "lastCompletedAt = firstSlot > block.timestamp + DRAW_INTERVAL",
     "lastCompletedAt = firstSlot > type(uint256).max - DRAW_INTERVAL"),
    ("renounce allowed", "function renounceOwnership() public view override onlyOwner { revert RenounceDisabled(); }",
     "function renounceOwnership() public override onlyOwner { _transferOwnership(address(0)); }"),
    ("pinned: bounds read from the proxy, not its aggregator", "address source = _boundsSource();", "address source = address(PRICE_FEED);"),
    ("pinned: an aggregator with no code used for bounds", " && address(uint160(word)).code.length > 0) {", ") {"),
    ("pinned: an aggregator word above the address range used", "if (word <= type(uint160).max && address", "if (address"),
    ("pinned: a short aggregator() return decoded", "if (ok && ret.length >= 32) {", "if (ok) {"),
    ("pinned: a short bounds return decoded", "if (!ok || ret.length < 32) return (false, 0);\n        int256 v", "if (!ok) return (false, 0);\n        int256 v"),
    ("pinned: a bound outside int192 accepted", "if (v != int256(int192(v))) return (false, 0);", ""),
    ("pinned: a max of zero is a ceiling", "if (ok && bound > 0 && answer >= bound)", "if (ok && answer >= bound)"),
    ("pinned: an old phase's round read after the next phase began", "if (nextStart != 0 && updatedAt >= nextStart) return 0;", ""),
    ("pinned: an old phase's round at the next phase's start accepted", "updatedAt >= nextStart) return 0;", "updatedAt > nextStart) return 0;"),
    ("pinned: min bound exclusive", "if (ok && answer <= bound) return 0;", "if (ok && answer < bound) return 0;"),
    ("pinned: max bound exclusive", "bound > 0 && answer >= bound) return 0;", "bound > 0 && answer > bound) return 0;"),
    ("scaled anchor of zero passed on", "            if (anchor == 0) anchor = 1;\n", "\n"),
    ("token or feed with no code accepted", "if (usdc.code.length == 0 || priceFeed.code.length == 0) revert InvalidAddress();", ""),
    ("sequencer feed with no code accepted", "if (sequencerFeed != address(0) && sequencerFeed.code.length == 0) revert InvalidAddress();", ""),
    ("SeasonArc link with no code accepted", "if (address(SeasonArc).code.length == 0) revert InvalidAddress();", ""),
    ("a draw sized to nothing runs", "if (amount == 0 && !closing) {", "if (false) {"),
    ("resolved tickets not counted for the sweep", "totalTicketsSold += n - e.free;", "totalTicketsSold += 0;"),
    ("escrow kept after release", "        treasuryEscrow = 0;\n        treasuryBalance += released;", "        treasuryBalance += released;"),
    ("down scan never finishes at the bottom", "if (sw == 0) w.dDone = true;", "if (false) w.dDone = true;"),
    ("down mask at the top bit", "& (bit == 255 ? type(uint256).max : (uint256(1) << (bit + 1)) - 1);", "& ((uint256(1) << (bit + 1)) - 1);"),
    ("tier one count rounds down", "uint256 k1 = (n * T1_WIN_BPS + BPS - 1) / BPS;", "uint256 k1 = (n * T1_WIN_BPS) / BPS;"),
    ("all-tier count rounds down", "uint256 k3 = (n * (T1_WIN_BPS + T2_WIN_BPS + T3_WIN_BPS) + BPS - 1) / BPS;",
     "uint256 k3 = (n * (T1_WIN_BPS + T2_WIN_BPS + T3_WIN_BPS)) / BPS;"),
    ("sequencer with no start time accepted", "|| startedAt == 0 || startedAt > block.timestamp", "|| startedAt > block.timestamp"),
    ("sequencer start in the future accepted", "|| startedAt > block.timestamp\n", "\n"),
    ("sweep claim at a zero rate allowed", "if (sweepRate == 0) revert NothingToClaim();", ""),
    # Free tickets, the usual buy and winner counts on paid tickets.
    ("free tickets without a paid ticket in the draw", "if (p.lastEpoch != currentEpoch || p.epochTickets == 0) return 0;", ""),
    ("free tickets a draw early", "if (played < FREE_FROM) return 0;", "if (played + 1 < FREE_FROM) return 0;"),
    ("free tickets above the maximum", "if (n > FREE_MAX) n = FREE_MAX;", ""),
    ("free tickets above the usual buy", "if (n > usual) n = usual;", ""),
    ("free tickets above the paid tickets held", "if (n > p.epochTickets) n = p.epochTickets;", ""),
    ("free tickets claimed twice in a draw", "lastFreeEpoch[msg.sender] = epochId;", ""),
    ("free tickets not counted as free", "e.free += uint32(count);", ""),
    ("usual buy counts every draw", "if (p.drawsPlayed <= FREE_FROM) p.qualTickets += 1;", "p.qualTickets += 1;"),
    ("usual buy keeps a refunded draw", "if (p.drawsPlayed <= FREE_FROM) p.qualTickets -= p.epochTickets;", ""),
    ("free tickets sized on", "uint256 paid = n - e.free;", "uint256 paid = n;"),
    ("winners counted on every ticket", "uint256[3] memory c = winnerCounts(n - e.free);", "uint256[3] memory c = winnerCounts(n);"),
    ("free tickets after picks close", "if (block.timestamp >= uint256(e.slot) - PICK_CUTOFF) revert PicksClosed();\n        if (totalTicketsSold > 0 && block.timestamp > lastCompletedAt + BUY_HALT_AFTER) revert GameStalled();\n        uint256 count",
     "if (totalTicketsSold > 0 && block.timestamp > lastCompletedAt + BUY_HALT_AFTER) revert GameStalled();\n        uint256 count"),
    # Changing a pick.
    ("a pick changed twice", "if (t.owner != msg.sender || t.epoch != epochId || pickChanged[ticketId]) revert PickNotChangeable();",
     "if (t.owner != msg.sender || t.epoch != epochId) revert PickNotChangeable();"),
    ("anyone changes a pick", "if (t.owner != msg.sender || t.epoch != epochId || pickChanged[ticketId]) revert PickNotChangeable();",
     "if (t.epoch != epochId || pickChanged[ticketId]) revert PickNotChangeable();"),
    ("a vacated position not recorded", "vacated[epochId][from].push(t.pos);", ""),
    ("a vacated position at the probe not counted", "gone := add(gone, iszero(gt(mload(p), mid)))", "gone := add(gone, lt(mload(p), mid))"),
    ("the count skips the last vacated position", "let end := add(p, shl(5, n))", "let end := add(p, shl(5, sub(n, 1)))"),
    ("search settles one high", "if (mid - gone >= rank) hi = mid; else lo = mid + 1;", "if (mid - gone > rank) hi = mid; else lo = mid + 1;"),
    ("search range too short", "uint256 hi = rank + n;", "uint256 hi = rank + n / 2;"),
    ("a search never left for a fresh call", "                    if (units > budget) break;\n", "\n"),
    ("a search not charged to the budget", "                    budget -= units;\n", "\n"),
    ("a search charged per line, not per line placed", "uint256 units = (lines * vacated[epochId][b].length) / VACATED_PER_UNIT;",
     "uint256 units = (vacated[epochId][b].length) / VACATED_PER_UNIT;"),
    ("a repeat buy ignores a change", "        if (t.paid > 0) players[msg.sender].lastBucket = uint64(prediction);\n", "\n"),
    ("departures uncapped", "if (vacated[epochId][from].length >= MAX_DEPARTURES) revert DeparturesFull();", ""),
    ("departures capped one late", "if (vacated[epochId][from].length >= MAX_DEPARTURES) revert DeparturesFull();",
     "if (vacated[epochId][from].length > MAX_DEPARTURES) revert DeparturesFull();"),
    ("free tickets claimed into a full field", "        if (e.tickets + count > MAX_FIELD) revert FieldFull();\n        lastFreeEpoch", "        lastFreeEpoch"),
    ("a free ticket's changed pick becomes the last pick", "if (t.paid > 0) players[msg.sender].lastBucket", "players[msg.sender].lastBucket"),
    ("receiver: scan floor ignores the tickets found", "gasleft() < SCAN_GAS_FLOOR + n * CREDIT_GAS_EACH", "gasleft() < SCAN_GAS_FLOOR",
     "cre/contracts/BullsKeeperReceiver.sol"),
    ("receiver: scan can stop before its first ticket", "if (i > 0 && gasleft() < SCAN_GAS_FLOOR", "if (gasleft() < SCAN_GAS_FLOOR",
     "cre/contracts/BullsKeeperReceiver.sol"),
    ("receiver: a refunded free ticket queued for credit", "if (paid > 0) ids[n++] = end;", "ids[n++] = end;",
     "cre/contracts/BullsKeeperReceiver.sol"),
    ("keeper script: a refunded free ticket queued for credit", "due = paid > 0;", "due = true;", "script/Settle.s.sol"),
]

FAST = ["--no-match-contract", "Invariants|GasTest"]
SLOW = ["--match-contract", "Invariants"]


def run(tree, args, timeout):
    env = dict(os.environ)
    env.setdefault("FOUNDRY_PROFILE", "test")  # FOUNDRY_PROFILE=default where the test profile runs short of memory
    cmd = ["forge", "test", "--offline", "--force"] + args
    solc = os.environ.get("SOLC_PATH")
    if solc:
        cmd += ["--use", solc]
    try:
        r = subprocess.run(cmd, cwd=tree, env=env, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return "timeout"
    out = r.stdout + r.stderr
    if "Compiler run failed" in out or "Error (" in out:
        return "stillborn"
    fails = [line for line in out.splitlines() if "[FAIL" in line]
    passed = "Suite result: ok" in out and " 0 failed" in out
    if not fails and passed and r.returncode == 0:
        return "survived"
    # Only a failing test kills. A build or run that dies for another reason (the compiler out of
    # memory, say) is reported and not counted. A mutant whose only failures are in a fixture's
    # setUp broke the fixture rather than failing a check, so it is reported and not counted.
    if not fails:
        last = [line for line in out.splitlines() if line.strip()][-1:] or [""]
        return "error (" + last[0].strip()[:60] + ")"
    if all("setUp()" in line for line in fails):
        return "setup only"
    return "killed"


def make_tree(base):
    tree = tempfile.mkdtemp(prefix="mut-", dir=base)
    for name in ("src", "test", "script", "sim", "cre"):
        shutil.copytree(os.path.join(ROOT, name), os.path.join(tree, name))
    for name in ("lib", "node_modules"):
        os.symlink(os.path.join(ROOT, name), os.path.join(tree, name))
    shutil.copy(os.path.join(ROOT, "foundry.toml"), tree)
    # test/Variants.t.sol reads VARIANTS.md.
    shutil.copy(os.path.join(ROOT, "VARIANTS.md"), tree)
    return tree


def target(i):
    """The file mutant i changes, relative to the repository root."""
    return M[i][3] if len(M[i]) > 3 else os.path.join("src", "BullsTF.sol")


def one(i, base):
    name, old, new = M[i][:3]
    src = open(os.path.join(ROOT, target(i))).read()
    if src.count(old) != 1:
        return i, f"pattern matched {src.count(old)} times"
    tree = make_tree(base)
    with open(os.path.join(tree, target(i)), "w") as f:
        f.write(src.replace(old, new))
    verdict = run(tree, FAST, 3600)
    if verdict == "survived":
        verdict = run(tree, SLOW, 3600)
        verdict = verdict + " (invariants)" if verdict != "survived" else "survived"
    shutil.rmtree(tree, ignore_errors=True)
    return i, verdict


def main():
    workers = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    # Optional mutant numbers after the worker count run only those, for rechecking survivors.
    chosen = [int(x) - 1 for x in sys.argv[2:]] or list(range(len(M)))
    base = tempfile.mkdtemp(prefix="bulls-mutation-")
    # The unbroken contract must pass first: a test that fails anyway would count every mutant
    # as caught.
    tree = make_tree(base)
    for args, limit in ((FAST, 3600), (SLOW, 3600)):
        verdict = run(tree, args, limit)
        if verdict != "survived":
            shutil.rmtree(base, ignore_errors=True)
            sys.exit(f"the unmutated tree does not pass ({verdict}); fix that before mutating")
    shutil.rmtree(tree, ignore_errors=True)
    results = {}
    with ThreadPoolExecutor(max_workers=workers) as ex:
        for i, verdict in ex.map(lambda i: one(i, base), chosen):
            results[i] = verdict
            print(f"{i + 1:>3}. {verdict:<22} {M[i][0]}", flush=True)
    killed = sum(1 for v in results.values() if v.startswith("killed"))
    timeouts = sum(1 for v in results.values() if v == "timeout")
    errors = sum(1 for v in results.values() if v.startswith("error"))
    stillborn = sum(1 for v in results.values() if v == "stillborn")
    setup = sum(1 for v in results.values() if v.startswith("setup only"))
    print(f"\n{killed} of {len(results)} killed"
          + (f", {timeouts} timed out (not counted as killed)" if timeouts else "")
          + (f", {errors} ended in an error (not counted as killed)" if errors else "")
          + (f", {stillborn} did not compile (fix the mutant)" if stillborn else "")
          + (f", {setup} failed only in a fixture's setUp (not counted as killed)" if setup else ""))
    shutil.rmtree(base, ignore_errors=True)


if __name__ == "__main__":
    main()
