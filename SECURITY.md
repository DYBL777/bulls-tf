# Security

**This code is unaudited and is not deployed.** No third party has reviewed it, there is no
mainnet or testnet deployment, and the licence does not permit production use before
1 February 2030. There is no bug bounty, and no funds are at risk anywhere, because nothing is
live.

If you find a flaw, please write to dybl7@proton.me rather than publishing it first. A reply may
take a few days. What is offered in return is credit, said plainly rather than as a formality.
Known limitations are in [KNOWN_ISSUES.md](KNOWN_ISSUES.md); a report about one of them is still
worth sending.

## Trust

| Party | What it can do | What it cannot do |
|---|---|---|
| Owner | start the game once; withdraw released treasury; transfer ownership in two steps | set a prize, pick a winner, change a feed or a setting, pause, stop a settlement, move the pot or a player's credit, renounce |
| Anyone | settle, carry a settlement on, credit tickets, close a stalled game, send the beneficiary its residue | choose the settlement price: within one phase of the feed's proxy, only the first round at or after the slot is accepted (KNOWN_ISSUES 6 has the exception) |
| Chainlink | publish the price and the sequencer status the game reads; replace the aggregator behind a feed's proxy (KNOWN_ISSUES 6 and 7) | be swapped for another feed: both feed addresses are fixed at deploy |
| Circle | freeze or seize USDC | (KNOWN_ISSUES 8) |
| Beneficiary | receive what rounding leaves, what a stall close's per-ticket share leaves over, and anything sent to the contract uninvited, once the game has ended | anything else |

The owner's key is needed only to start the game and to withdraw released treasury. If it is lost,
the released treasury stays in the contract; every other call goes on without it.

External calls: USDC (`safeTransfer`, `safeTransferFrom`, `balanceOf`), the price feed, the
aggregator behind it and the sequencer feed (read only, inside `try` or by `staticcall` with the
return checked before decoding), and SeasonArc (a pure library reached by
`DELEGATECALL`, vendored unedited). Every entry point that moves money or calls out is
`nonReentrant`.

## Claims and the tests behind them

Each claim in the README, and the test that checks it.

| Claim | Where |
|---|---|
| The contract matches the model of the game's money to the unit, through four seasons | `test/Season.t.sol` (`test_flatSeasonMatchesTheModel`, `test_growingSeasonMatchesTheModel`, `test_bumpySeasonWithCancelsAndALateCrowdMatchesTheModel`, `test_stalledSeasonMatchesTheModel`) |
| The money balances after every step of random seasons, and an ended game empties | `test/Invariants.t.sol` (`invariant_all`, `testFuzz_structuredSeasons`) |
| In a flat season each draw is sized above the one before, and the last pays the whole pot | `test/Game.t.sol` (`test_everyDrawPaysMoreThanTheOneBefore`, `test_theLastDrawPaysTheWholePotAndWithholdsNothing`, `test_aWholeSeasonDrainsToZero`) |
| The game hands SeasonArc what it claims, and a scaled last prize that rounds to zero is not read as the opening draw | `test/Season.t.sol` (`test_aScaledAnchorThatFloorsToZeroIsNotReadAsTheOpeningDraw`) |
| The walk puts every ticket in the same tier as a brute-force ranking | `test/Ranking.t.sol` (`testFuzz_theWalkAgreesWithTheReference`, `testFuzz_theWalkAgreesWithTheReferenceOnDollarSteps`) |
| Ties: the earlier ticket ranks first; an exact tie across the price goes below | `test/Ranking.t.sol` (`test_withinABucketTheFirstBuyerRanksFirst`, `test_anExactTieAcrossThePriceGoesBelow`) |
| Only the first round at or after the slot settles, and the price agrees with BullsEthCRE's read | `test/Pinned.t.sol` (`test_onlyTheFirstRoundAtOrAfterTheSlotSettles`, `testFuzz_samePriceAsBullsEthCre`) |
| The feed's answer bounds are read through its proxy | `test/Pinned.t.sol` (`test_throughAProxyTheAggregatorsMinimumIsRefused`, `test_throughAProxyTheAggregatorsMaximumIsRefused`) |
| A down sequencer stops settlement | `test/Game.t.sol` (`test_aDownSequencerStopsSettlement`, `test_theSequencerGraceIsAFullHour`) |
| The treasury is paid only for draws that run; a small draw is refunded and reopens | `test/Game.t.sol` (`test_escrowIsReleasedOnlyWhenTheDrawResolves`, `test_anUnderfilledDrawIsRefundedAndReopensAsTheSameDraw`) |
| The late-entry price applies where it says, and a refunded draw is not a draw played | `test/Game.t.sol` (`test_theLatePriceAppliesFromDraw21ToWalletsWithTenOrFewerDraws`, `test_aCancelledDrawIsNotADrawPlayed`) |
| Anyone can credit a winner, once | `test/Game.t.sol` (`test_settleTicketsCreditsTheOwnerWhoeverCallsItAndOnlyOnce`) |
| A stall close refunds the open draw and shares the pot per ticket, then drains to zero | `test/Stall.t.sol` (`test_theStallRefundsTheOpenDrawAndSweepsThePotPerResolvedTicket`, `test_afterAStallEverythingDrainsToZero`) |
| A full draw cannot be closed early, and a sequencer that does not recover cannot lock the game | `test/Stall.t.sol` (`test_aFullDrawBeforeItsSlotCannotBeClosed`, `test_aSequencerThatNeverRecoversCannotLockTheGame`) |
| Ownership cannot be renounced and moves in two steps | `test/Game.t.sol` (`test_renounceIsDisabledAndTransferTakesTwoSteps`) |
| 35% is the lowest opening that keeps draw one's tier-three prize above the ticket at 10,000 wallets | `test/Opening.t.sol` (`test_theShippedOpeningKeepsDrawOneAboveTheTicket`) |
| When players only leave, no draw's prize per ticket falls, at any allowed opening | `test/Opening.t.sol` (`testFuzz_playersLeavingDoNotLowerThePrizePerTicket`, `test_aGrowingCrowdDoesNotLowerThePrizePerTicket`) |
| At 35%, a 5% shrink a draw has no draw sized below the one before | `test/Opening.t.sol` (`test_theShippedOpeningCarriesAFivePercentShrink`, `test_theHighestOpeningAShrinkingCrowdAllows`) |
| The constructor refuses a token, feed or library link with no code | `test/Constructor.t.sol` (`test_everyCalledAddressMustHoldCode`) |
| The deploy script ships the right settings on each chain and refuses a wrong feed | `test/Scripts.t.sol` (`test_deployOnBaseShipsBullsETHtf`, `test_deployOnArbitrumShipsBullsBTCtf`, `test_deployOnBaseSepoliaShipsTheDemo`, `test_deployRefusesTheWrongFeedAndOtherChains`) |
| Breaking the contract one rule at a time, 93 ways, is caught by the suite | `tools/mutate.py` (result in SECURITY.md) |
| It runs against the real feeds and USDC on each chain | `test/fork/Fork.t.sol` (needs RPC access; not yet run) |

## What the suite holds the contract to

| Suite | Tests | What it checks |
|---|---:|---|
| `Ranking.t.sol` | 10 | the walk against a brute-force ranking of every ticket, on random fields full of ties and on random one-sided fields (the price above or below every prediction), on one-cent and on one-dollar steps; BullsEthCRE's cutoff rule on every ticket not tied at a cutoff; fields at the floor, at the ceiling, and a price above it |
| `Boundaries.t.sol` | 8 | ranking across the 256- and 65,536-bucket edges of the bitmaps, half-step ties, walks spanning calls; the first-slot stall rule; the feed-upgrade cases of KNOWN_ISSUES 6 |
| `Pinned.t.sol` | 19 | BullsEthCRE's `_readPinnedPrice`, copied with the slot passed in, beside BullsTF's on 2,000 random feed histories (phase changes, stale rounds, bounds, missing rounds): with the copy's `answeredInRound` check off, the same answer every time, and with it on, a difference only where `answeredInRound` is behind the round id; `answeredInRound` behind its id or zero settling; the rule's unit cases; the answer bounds read through a proxy from its aggregator, each fallback (no aggregator, one with no code, an empty or out-of-range return), and a full draw at a bound running on to the stall close |
| `Season.t.sol` | 6 | four seasons against `sim/bulls.py` (one closed by the stall hatch), every figure to the unit including the SeasonArc rule each draw was sized by, then every claim made and the contract emptied; a scaled last prize that floors to zero, sized by the arc and not as an opening draw; a draw sized to nothing, refunded and rerun |
| `Opening.t.sol` | 8 | the shipped 35% opening run through the linked library the way the contract calls it: the lowest opening keeping draw one's tier-three prize above the ticket at 10,000 wallets, a steady crowd's climb, the highest opening each steady shrink allows (both sides), the prize per ticket when players only leave (fuzzed, any allowed opening) and when the crowd grows (with the late price), and the two ways winner-count rounding moves a tier's prize per winner |
| `Game.t.sol` | 47 | schedule, buying, standing predictions, escrow, sizing worked by hand, the closing draw, the late-entry price on both of its lines, cancelled draws, claims, treasury, ownership, sequencer (down, recovering, unreadable, no start time, a start time ahead), wrong rounds, phase guards before, during and after a season, the demo settings running a draw |
| `Stall.t.sol` | 18 | the stall close, the guard for a full draw before and after its slot, the events of a close and a refund, a late cancellation reaching the sales stop, a sequencer that never recovers, the sweep, the residue (including a short one, and a shortfall beyond the beneficiary's share, which pays nothing), a pot smaller than the resolved tickets going whole to the beneficiary, the sales stop |
| `Constructor.t.sol` | 6 | every bound one step past its edge, every edge accepted, every shipped setting including the demo; a token, feed, sequencer feed or SeasonArc link with no code refused |
| `Scripts.t.sol` | 10 | the deploy script on each chain id, its feed, decimals and sequencer checks and its SeasonArc link check; the keeper finding the round, settling with a hand-picked round across a feed upgrade, crediting only what is due, and doing nothing before the start or after the end |
| `Invariants.t.sol` | 2 | a random campaign of 9,600 calls, weighted so that silence and the stall close are one call in forty each, and 24 structured seasons, with the properties below after every step and any arithmetic panic a failure |
| `fork/Fork.t.sol` | 3 | the shipped addresses, the pinned read and the aggregator's real bounds against Base, Arbitrum One and Base Sepolia (needs RPC; not run) |
| `gas/` | 11 | GAS.md's figures, under their own profiles; at the field cap, every ticket's tier read back against the winner counts, and the books |

The deploy script has also been run with `--broadcast` against a local chain started as Base (8453)
and as Base Sepolia (84532), with stand-in contracts at the shipped feed, token and sequencer
addresses: forge placed SeasonArc through the CREATE2 deployer, the script's link check passed, and
the game deployed linked to it. That checks the script and the link, not the real feeds
(KNOWN_ISSUES 2).

The full list of what each test asserts is in its file; every test name says what it checks. The
suite passes under the test profile (optimizer off) and under the default profile, which compiles
with the shipping settings.

### Properties checked after every step of the invariant campaigns

- **Exact books.** `USDC held == prizePot + treasuryBalance + treasuryEscrow + prizesOwed +
  refundsOwed + totalUnclaimed + sweepPool + beneficiaryOwed + (sent uninvited, not yet paid
  out as residue)`.
- **Owed equals carried.** `prizesOwed` equals the sum of `tierOf` prizes over unsettled tickets
  of resolved draws; `refundsOwed` equals what unsettled tickets of refunded draws paid;
  `totalUnclaimed` equals the sum of every player's credit.
- **Shapes.** No escrow outside an open draw; no pot after the end.
- **No panics.** A refusal the game means is expected; an arithmetic or array panic in any call
  fails the run.
- **Nothing stuck.** At the end of every run the game is wound up, every ticket credited, every
  claim made and the treasury withdrawn, and the contract must hold zero.

### Mutation

`tools/mutate.py` makes 93 copies of the contract, each with one rule broken (a comparison
flipped, a bound moved by one, a line removed), and runs the suite on each. Only a failing test
counts as a kill. A mutant the suite passes is a gap in the tests or a change that does not alter
behaviour. A mutant that runs out of time, whose run ends in an error without a failing test, or
that does not compile, is reported as such and not counted as killed, and so is one whose only
failures are in a fixture's `setUp`.

Result: all 93 killed by a failing test, in one run. Earlier runs showed where the tests had been
loose, and each gap was closed with a test:

- the late-price start and threshold, moved by one, cannot land on a draw at 30 draws: both lines
  are also tested on a 10-draw deployment where they do;
- a tier line falling exactly on the last ticket of a bucket could be reported as the next
  bucket at position zero, the same winners with a misleading `boundaries()`: now pinned;
- the aggregator's minimum and maximum checks were reached only by the random differential:
  both are now tested directly.

Each mutant is listed in `tools/mutate.py`.

## Narrowing casts

The lint for casts that can truncate is off (`foundry.toml`), because it cannot see the bounds
below. Each cast in `src/BullsTF.sol`, and what keeps it in range:

| Cast | Bound |
|---|---|
| `uint32(currentDraw)` | at most `TOTAL_DRAWS`, at most 156 (constructor) |
| `uint32(epochId)` | one epoch per draw or cancellation, each a full interval apart |
| `uint64(slot)` | a timestamp |
| `uint64(prediction)` | at most `MAX_PREDICTION`, at most 2**28 (constructor, `_buy`) |
| `uint32(pos)`, `uint32` ticket counts | at most `MAX_FIELD`, at most 1,111,110 (constructor) |
| `uint64(price)` paid | at most 3 x `TICKET_PRICE`, at most `type(uint64).max` (constructor) |
| `uint128(price)` settled | refused above `type(uint128).max` (`settleDraw`) |
| `uint64(b)` boundary bucket | an occupied bucket, at most `MAX_PREDICTION` |
| `uint32(k - placed)`, `uint32(cnt)` | at most the field |
| `uint256(answer)` | refused unless positive (`_readPinnedPrice`) |
| `address(uint160(word))` | used only when `word` is at most `type(uint160).max` (`_boundsSource`) |
| `int192(v)` | used only to test the range: a value that changes under it is read as absent (`_readInt192`) |
