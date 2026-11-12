# Changelog

Code changes only, newest first: each entry is what was wrong and what fixed it. Changes to
NatSpec, comments and documentation are collected in one section at the end.

## 0.3.4

The contract is unchanged (18,726 runtime bytes); a test suite was added and the vendored
SeasonArc moved.

- **The opening share was not pinned.** PROBLEM: nothing tested why draw one is sized to 35%, or
  what a shrinking or growing crowd does at that opening. SOLUTION: `test/Opening.t.sol`, 8 tests
  run through the linked library the way the contract calls it: 35% is the lowest opening that
  keeps draw one's tier-three prize above the ticket at 10,000 wallets; a steady crowd climbs about
  7.1x; at 35% a 5% shrink a draw has no draw sized below the one before; the highest opening each
  steady shrink allows, pinned from both sides; when players only leave, the prize per ticket does
  not fall at any allowed opening (fuzzed); a growing crowd with the late price does not lower it;
  and the two ways rounded-up winner counts move a tier's prize per winner in a small field.
- **SeasonArc re-vendored at 1.1.6** (commit `23c0357`). One comment changed upstream, and the
  folder carries the new upstream tests; the compiled code is identical to 1.1.5 with the metadata
  hash excluded, at 1,310 runtime bytes. The metadata hash differs, so the deployed copy's address
  differs from a 1.1.5 build's.

## 0.3.3

The contract is unchanged (18,726 runtime bytes); the tests, the mutation check and the vendored
SeasonArc changed.

- **The link-check test failed on forge 1.8.1.** PROBLEM:
  `test_theLinkCheckFindsALinkAndRefusesAMissingOne` assumed nothing sits at SeasonArc's address
  during a test; forge 1.8.1 places the library there, so the refusal did not happen and the test
  failed. SOLUTION: the test sets the address up itself for each case (no library, a library the
  game does not link, a library the game links), so it passes on forge 1.5.1 and 1.8.1.
- **The mutation check could count every mutant as caught.** PROBLEM: `tools/mutate.py` counted
  any failing test as a catch and never ran the unbroken contract first, so a test that fails
  anyway (as the one above did on forge 1.8.1) would mark all 93 mutants killed. SOLUTION: it runs
  the unmutated tree first and stops if anything fails.
- **SeasonArc re-vendored at 1.1.5** (commit `6af3487`). Comments trimmed upstream and a
  DESIGN.md added; the compiled code is identical to 1.1.4 with the metadata hash excluded, at
  1,310 runtime bytes. The metadata hash differs, so the deployed copy's address differs from a
  1.1.4 build's.

## 0.3.2

- **`answeredInRound` no longer read.** PROBLEM: the pinned read, ported from BullsEthCRE, refused a
  round whose `answeredInRound` was behind its id. Chainlink marks the field deprecated, the feed
  is fixed for the life of the contract, and an aggregator reporting zero there would have had
  every round refused and every full draw ended by a stall close, while the slot and firstness
  checks already pin the round. SOLUTION: the field is not read. The BullsEthCRE differential runs
  its copy with that check switched off, and shows that with it on the two differ only there.
- **Treasury withdrawals filterable by recipient.** PROBLEM: `TreasuryWithdrawn` did not index
  its recipient. SOLUTION: it does.
- **A clean build** (`test/`, `foundry.toml`). PROBLEM: the build printed three mutability warnings
  and four divide-before-multiply lints from test files, and lint notes for test cheatcodes and
  for the mocks' struct fields and naming. SOLUTION: the test code fixed, and the cheatcode lint
  turned off with the reason stated; the build prints nothing. The mutant for the removed check is
  gone, 93 in all.

## 0.3.1

- **A scaled last prize of zero.** PROBLEM: each draw passes SeasonArc the last prize scaled to
  the new field; if that floored to zero, SeasonArc would read it as the season's first draw and
  size the opening share of the pot mid-season. Not reached in any modelled or random season (it
  needs a last prize of about a tenth of a cent or less). SOLUTION: a scaled anchor of zero is
  passed as one.
- **Addresses with no code.** PROBLEM: the constructor accepted any non-zero address for the
  token, the price feed and the sequencer feed, and any SeasonArc link; outside the deploy
  script, a mistyped address deployed a game that could not run, and SeasonArc runs by
  `DELEGATECALL` with the game's money. SOLUTION: the constructor refuses a token, feed,
  sequencer feed (when set) or SeasonArc link with no code at its address.
- **The keeper script** (`script/Settle.s.sol`). PROBLEM: before the start and after the end it
  did nothing without saying so, and the search back for the first round had no bound.
  SOLUTION: it says why it is idle, and the search stops at 20,000 rounds with a pointer to
  `settleWith`.
- **The invariant campaign** (`test/Invariants.t.sol`). PROBLEM: every handler call swallowed
  every revert, so an arithmetic panic looked like an ordinary refusal; silence and the stall
  close were each one call in twenty, so many random runs ended early in a season; the structured
  campaign asked for 100 to 159 tickets a draw, but the handler's bound of 140 wrapped 141 to 159
  round to 1 to 19, so over a quarter of its draws were cancelled. SOLUTION: panics are counted and
  the invariants require none; silence and the stall close are one call in forty; the bound is
  160; both campaigns report draws resolved from draw 21 on.
- **Untested branches** (`test/`). PROBLEM: a draw sized to nothing, a stall whose per-ticket share
  is zero, buying and settling after the end, a sequencer with no or a future start time, the
  deploy script's decimals and sequencer refusals, and the one-dollar step through a draw had no
  test. SOLUTION: a test for each; the field-cap gas cases also read every ticket's tier back
  against the winner counts and check the books.
- **Mutation** (`tools/mutate.py`). PROBLEM: a mutant whose only failures were in a fixture's
  `setUp` counted as killed, though no check caught it; several branches had no mutant.
  SOLUTION: such a mutant is reported and not counted; fourteen mutants added, 94 in all.

## 0.3.0

- **Answer bounds read from the aggregator.** PROBLEM: the pinned read, ported from BullsEthCRE,
  read `minAnswer` and `maxAnswer` from the price feed's proxy, which does not expose them, so
  the check was skipped on every shipped feed and an answer held at a bound would have settled a
  draw. SOLUTION: the bounds are read from the aggregator behind the proxy, through its
  `aggregator()`, falling back to the feed itself when that read fails or does not return a
  contract. All three reads are low-level calls, so a missing function, an empty return or a
  value outside `int192` is skipped instead of reverting the settle. A round at a bound is refused
  (`BadRound`) and no later round stands in for it (KNOWN_ISSUES 7).
- **Mutation kills** (`tools/mutate.py`). PROBLEM: any failed run counted as a kill, so a mutant
  whose compiler was stopped for lack of memory would have been reported killed. SOLUTION: only a
  failing test counts; any other failure is reported as an error, a mutant that does not compile
  is reported as such, and neither is counted.
- **Season replay and the SeasonArc rule** (`test/Season.t.sol`). PROBLEM: the docs said each
  draw's SeasonArc rule is held to the model, but the replay never read it. SOLUTION: it reads the
  rule from `DrawSized` and requires the model's.
- **Fork test skip** (`test/fork/Fork.t.sol`). PROBLEM: two feed rounds sharing a timestamp ended
  the test early as a pass, skipping the bounds and USDC checks. SOLUTION: only the pinned-read
  check is skipped, and the run logs it.
- **Gas through a proxy** (`test/gas/Gas.t.sol`). PROBLEM: every gas case read the feed directly,
  so the cost of reading the bounds through a proxy was an estimate. SOLUTION: one case settles
  through a proxy stand-in, and GAS.md carries the figure.
- **Tests that claimed more than they checked.** PROBLEM: the constructor test said every edge
  deploys, but a dozen lower and relational edges were never tried; the stall test said a close
  after the end is refused, but never ran a season to the end. SOLUTION: the missing deploys and
  the after-the-end case.
- **The suite on the shipping settings** (`test/`). PROBLEM: the suite was run only with the
  optimizer off; under the default profile, which builds the deployed bytecode, six tests failed,
  because with the optimizer on a test's read of `block.timestamp` after `vm.warp` can return the
  time before the warp. The contract was not affected. SOLUTION: the tests read the clock with
  `vm.getBlockTimestamp()`, and the suite passes under both profiles.
- **Two untested paths** (`test/`). PROBLEM: one-sided fields were ranked only in fixed cases, and
  nothing showed `claimResidue` paying nothing when the shortfall exceeds the beneficiary's share.
  SOLUTION: a random test that puts the price above or below every prediction, and the shortfall
  case.
- **Typed-in figures in ECONOMICS** (`sim/economics.py`). PROBLEM: the late-price thresholds,
  where the late price gives way, the raid verdict, the opening margin and the settings the page
  quotes were typed in, so `--check` could not catch them going stale. SOLUTION: each is computed
  from the model, and the settings are read from `script/BullsSettings.sol`; the run stops if the
  model's settings disagree with that file.

## 0.2.2

- **Sales-stop bound.** PROBLEM: the constructor required only that sales stop more than one
  interval after the last completed draw, but after a late settlement the next draw's picks can
  close up to one interval and one buying window later, so settings it accepted could stop sales
  inside a healthy draw's buying window. SOLUTION: the stop must be at least one interval plus
  the shortest buying window. The shipped settings (7 days against 96 hours) are unchanged.

## 0.2.1

- **Full-draw stall guard before the slot.** PROBLEM: the guard that stops a full draw's likely
  losers closing the game applied only once the slot had passed. Before the first draw resolved,
  a draw could fill late and be closed by anyone in the day before its slot, ending the game.
  SOLUTION: an open draw with at least `MIN_FIELD` tickets may be stall-closed only
  `STALL_TIMEOUT` after its own slot, whether or not the slot has passed.
- **Unused state.** PROBLEM: `lastNetIncome` was written every draw and read by nothing.
  SOLUTION: removed (about 5,000 gas a draw, 22,000 on the first).
- **Keeper across a feed upgrade** (`script/Settle.s.sol`). PROBLEM: the keeper could not settle
  when the first round after the slot sits in the previous phase of the feed's proxy.
  SOLUTION: `settleWith(roundId)` settles with a round chosen by hand.
- **Deploy link check** (`script/Deploy.s.sol`). PROBLEM: nothing checked that the deployed game
  is linked to the SeasonArc this build places. SOLUTION: the deploy script checks both after
  deploying.

## 0.2.0

- **Winner share cap.** PROBLEM: the constructor accepted tier shares adding up to 15% of the
  field, left over from a stretching winner band that exact counts replaced. SOLUTION: at most
  10%.
- **Demo deployment** (`script/BullsSettings.sol`, `script/Deploy.s.sol`). PROBLEM: the deploy
  script knew only Base and Arbitrum One, and at 100 tickets a draw with one per wallet a small
  group of testers could not keep draws running. SOLUTION: Base Sepolia demo settings (50 tickets
  a draw, five per wallet, no sequencer feed) on chain id 84532; the deploy script checks the
  sequencer only where there is one.

## 0.1.0

First version: BullsEthCRE's prediction game on Lettery TF 1.4.4-preview's season framework,
sized by SeasonArc (linked unedited).

- **Outcome.** Chainlink VRF and 6-of-42 matching replaced by a price feed. A draw settles on the
  first round at or after its slot (`_readPinnedPrice`, BullsEthCRE v1.17's, unchanged) after the
  sequencer check (BullsEthCRE's).
- **Winners.** Ranked by distance from the settled price on-chain, by the pigeonhole walk
  (`_walk`, `_scanDown`, `_scanUp`, `tierOf`), batched by `continueSettle`. Exact counts: tier
  lines at 1%, 4% and 10% of the field, each rounded up. Same prediction: first bought ranks
  first. Equal distance either side: the lower prediction ranks first.
- **No restricted caller.** BullsEthCRE's keeper-submitted cutoffs are not carried over;
  settlement and crediting are open to anyone.
- **Last draw.** Withholds no reseed and pays the whole pot, spread across the tiers in their
  usual proportions. Replaces Lettery TF's end-of-season rebate.
- **Minimum field.** A draw under `MIN_FIELD` is refunded in full and reruns as the same draw.
- **Fixed slot.** A draw's slot is set when it opens and does not move.
- **Stall guard.** A draw past its slot with at least `MIN_FIELD` tickets may be stall-closed
  only `STALL_TIMEOUT` after its own slot. Before the first draw, the stall clock starts one
  interval before the first slot.
- **Fixed feeds.** Price feed and sequencer feed are immutable; there is no setter.
- **Prediction ceiling.** `MAX_PREDICTION`, with a summary bitmap, bounds the walk.
- **Removed.** The lottery, VRF request, fulfil and timeout code, the lender (the money seam is
  `_receive` and `_pay` over plain USDC), the jackpot stockpile, bonus weeks and roll-down, the
  closing bonus fund, and the per-ticket rebate. None of BullsEthCRE's OG tier, VC seed or
  dormancy waterfall is carried over.
- **Kept from Lettery TF.** Treasury escrow, late-entry price, anchored schedule, per-ticket
  anchor scaling, buy halt, stall close with per-ticket sweep, residue claim (a short payment now
  keeps the rest of the debt), solvency view, two-step ownership with renounce disabled.

## NatSpec, comments and documentation

- 0.3.4: README states what a shrinking crowd does to the prize per ticket and why the opening is
  35%; KNOWN_ISSUES 12 adds how rounded-up winner counts move a tier's prize per winner.
  README then cut to a shorter layout: the opening says what the contract decides for players,
  the full settings table and the ranking rules move to OPERATIONS, the claim-to-test table and a
  Beneficiary row to SECURITY.
- 0.3.3: the deploy script carries the full licence header; README and OPERATIONS name SeasonArc
  1.1.5 and both forge versions, the late-raid threshold reads "between 15% and 20%", and
  `solvency()` before the start is described as zero owed. Authorship worded as in the DYBL
  primitives repository, and the demo's USDC named as Circle's test token.
- 0.3.2: SeasonArc named by version and upstream commit; the zero-size cancel in the README and
  KNOWN_ISSUES 16; the stall sweep stated as per ticket whatever each paid; the fork suite
  described the same way everywhere; authorship credited to the author without a name. Later, with
  the contract unchanged: SeasonArc re-vendored at commit `7096640` (library source unchanged, tests
  added upstream), "one of the DYBL sizing libraries", and KNOWN_ISSUES 18 states that credited
  prizes and refunds have no deadline. README restructured: it opens on the sizing question and
  SeasonArc, with "Why it exists", "What is different" and "Where Chainlink fits" sections, the
  BullsEthCRE lineage condensed, the test commands moved to OPERATIONS "Build", and a contact line.
  Then brought to the later Lettery TF layout: a stack line, the rule in one line, a "Verified"
  table naming the test behind each claim, "How the code was checked", "Build and test", a
  repository table, status in one line at the top and in full at the end, and the lineage cut to
  one paragraph.
- 0.3.1: the contract header and KNOWN_ISSUES 5 name the feed-upgrade exception to "not chosen by
  whoever settles"; KNOWN_ISSUES 4 says the game, not the draw, is closed; KNOWN_ISSUES 6 measures
  the hour from the slot; KNOWN_ISSUES 8 says the residue claim pays the beneficiary only after
  players, treasury and sweep; KNOWN_ISSUES 9 adds the sequencer's ordering, 18 the unclaimed
  sweep share, 19 the code checks; the README's Beneficiary row includes the stall remainder, its
  invariant line lists what the campaign drives, and the pinned-read copy is described as changed
  only to take the slot; SECURITY.md notes what a lost owner key strands; OPERATIONS.md adds
  "Checking a deployment"; the forward-looking line in KNOWN_ISSUES 3 removed.
- 0.3.0: the live answer-bounds check and what it costs (contract header, `settleDraw`,
  `BadRound`, `_readPinnedPrice`, KNOWN_ISSUES 4, 6 and 7, README, runbook). Descriptive `@dev`
  on internal code moved to `@notice`; `@dev` kept for traps (the walk's reliance on the winner
  cap, the ceiling in `_scanUp`, the low-level bounds read). Wording that overstated an outcome
  corrected (prizes "rise", the late price "stops" a raid, "at most a tenth" of the field wins).
  KNOWN_ISSUES 5 and 22 point to Chainlink's feed page instead of restating its figures; the
  runbook names the signer and explorer key a broadcast needs; tool and test comments match what
  they do. Notices added for the errors and events whose names mislead
  (`GameStalled`, `TooEarly`, `InsufficientBalance`, `TicketBought`, `DrawCancelled`,
  `GameEnded`) and for the internal helpers, stated the constructor bounds on every parameter,
  corrected `tierOf`, `settleTickets` and the full-draw stall rationale, and fixed script, test
  and model comments that overstated what they cover. "No later round can stand in" qualified to
  one feed phase, added the phase-tolerance case to `BadRound`, replaced "full
  field" with "at least MIN_FIELD tickets" where it meant that, and moved the `Player` counter
  trap to `@dev`.
- 0.2.2: `DrawSized` states that what leaves the pot is the prizes owed, not the amount sized;
  the constructor comment on the sales stop states what the new bound guarantees.
- 0.2.1: notices for the events and errors a caller reads (`TicketSettled`'s tier 4 marks a
  refund), the constructor's `t` and `e`, `startGame`'s slot bounds, `settleDraw`'s zero-size
  cancel, `tierOf`'s revert, the public state, and that a draw's price and prizes are recorded
  when its settlement starts; the fork-suite variables and the narrowing-cast note in
  `foundry.toml` and `.gitignore`.
- 0.2.0: the demo settings state why each differs and what it costs; the winner-share check
  states the 10% rule.
- 0.1.0: written for this contract: `@notice` for callers, `@dev` only where a reader would
  otherwise trip.
