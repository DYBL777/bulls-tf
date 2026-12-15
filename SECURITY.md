# Security

**This code is unaudited and is not on mainnet.** No third party has reviewed it. 0.5.0 has run on
Base Sepolia and Arbitrum Sepolia, test networks, with test tokens
([SEPOLIA_TESTS.md](SEPOLIA_TESTS.md), seasons 17 to 20). The licence does not permit production use
before 1 February 2030. There is no bug bounty, and no real funds are at risk anywhere, because
nothing is live on a main network.

If you find a flaw, please write to dybl7@proton.me rather than publishing it first. A reply may
take a few days. What is offered in return is credit, said plainly rather than as a formality.
Known limitations are in [KNOWN_ISSUES.md](KNOWN_ISSUES.md); a report about one of them is still
worth sending.

## Trust

| Party | What it can do | What it cannot do |
|---|---|---|
| Owner | start the game once; withdraw released treasury; transfer ownership in two steps | set a prize, pick a winner, change a feed or a setting, pause, stop a settlement, move the pot or a player's credit, renounce |
| Anyone | settle, carry a settlement on, credit tickets, close a stalled game, send the beneficiary its residue; open any sealed ticket once picks have closed, with the prediction and secret its lock holds | choose the settlement price: within one phase of the feed's proxy, only the first round at or after the slot is accepted (KNOWN_ISSUES 6 has the exception); open a ticket to a pick other than the one sealed |
| A buyer | seal a pick, open its own ticket early, or leave it sealed, which holds the draw's settlement for the opening wait (an hour as shipped) and then loses | change a pick once bought, or move another ticket's place other than by dropping out of the ranking (KNOWN_ISSUES 9) |
| drand and the opener (`script/opener`) | the drand network publishes the key that opens the locks; the opener, or any buyer, has to send the openings before the wait runs out | neither can change a pick. If the key or the opener is late for a draw, the tickets left sealed lose, and if none was opened the draw is refunded (KNOWN_ISSUES 26) |
| Chainlink | publish the price and the sequencer status the game reads; replace the aggregator behind a feed's proxy (KNOWN_ISSUES 6 and 7) | be swapped for another feed: both feed addresses are fixed at deploy |
| CRE receiver (optional, `cre/`) | pass a workflow's reports on as calls to the game's open functions: settle, carry on, credit | hold funds, set a prize, pick a winner, change a setting, or accept a report from anyone but its forwarder (KNOWN_ISSUES 23) |
| Circle | freeze or seize USDC | (KNOWN_ISSUES 8) |
| Beneficiary | receive what rounding leaves, what a stall close's per-ticket share leaves over, what the last draw's sweep of short tiers does not divide, and anything sent to the contract uninvited, once the game has ended | anything else |

The owner's key is needed only to start the game and to withdraw released treasury. If it is lost,
the released treasury stays in the contract; every other call goes on without it. If it is stolen,
the holder can withdraw the released treasury not yet withdrawn to any address and, before the
season, start it at a time of their choosing; no owner call reaches the pot, a prize or credited
money. The receiver's owner can change its forwarder and workflow pins, so a stolen receiver key can
stop the CRE keeper; the calls go on by hand or from any address. OPERATIONS.md "Keys" covers
moving both to a multisig before a live season.

External calls: USDC (`safeTransfer`, `safeTransferFrom`, `balanceOf`), the price feed, the
aggregator behind it and the sequencer feed (read only, inside `try` or by `staticcall` with the
return checked before decoding), and SeasonArc (a pure library reached by
`DELEGATECALL`, vendored unedited). Every entry point that moves money or calls out is
`nonReentrant`.

## Claims and the tests behind them

Each claim in the README, and the test that checks it.

| Claim | Where |
|---|---|
| The contract matches the model of the game's money to the unit, through five seasons, one with tickets left sealed | `test/Season.t.sol` (`test_flatSeasonMatchesTheModel`, `test_growingSeasonMatchesTheModel`, `test_bumpySeasonWithCancelsAndALateCrowdMatchesTheModel`, `test_stalledSeasonMatchesTheModel`, `test_sealedSeasonWithShortTiersMatchesTheModel`) |
| The money balances after every step of random seasons, tickets left sealed and zero-seal buys among them, and an ended game empties | `test/Invariants.t.sol` (`invariant_all`, `testFuzz_structuredSeasons`) |
| A pick is sealed until opened; only its buyer opens it before picks close, anyone after; a wrong secret or prediction does not open it; opening ends when settlement starts | `test/SealedPicks.t.sol` (`test_aSealedTicketHasNoPickUntilItIsOpened`, `test_onlyTheBuyerOpensBeforePicksClose_anyoneAfter`, `test_theWrongSecretOrPredictionDoesNotOpen`, `test_noOpeningOnceSettlementHasStarted`) |
| A buy names its epoch, so one that lands after its draw has settled or been refunded is refused rather than taken into the next; a lock over `MAX_LOCK_BYTES` is refused | `test/SealedPicks.t.sol` (`test_aBuyNamingASettledDrawIsRefused`, `test_aBuyNamingARefundedEpochIsRefused`, `test_aBuyNamingALaterEpochIsRefused`, `test_aLockOverTheLimitIsRefused`) |
| Settlement waits for the opening up to the grace, a fully opened draw settles at its slot, and a ticket still sealed after the grace loses | `test/SealedPicks.t.sol` (`test_settlementWaitsWhileTicketsAreStillSealed`, `test_aFullyOpenedDrawSettlesAtTheSlot`, `test_afterTheGraceAStillSealedTicketLoses`) |
| A draw nobody opened is refunded; short tiers return their money to the pot, and in the last draw are swept over every paid ticket of the season while the winners found keep their prize | `test/SealedPicks.t.sol` (`test_aDrawNobodyOpenedIsRefunded`, `test_shortTiersReturnTheirMoneyToThePot`, `test_aShortTierBeforeTheLastStillReturnsToThePot`, `test_theClosingDrawSweepsShortTiersOverTheSeason`) |
| No ticket can be opened while a settlement spans calls, so what tickets can claim stays what is owed | `test/SealedPicks.t.sol` (`test_noOpeningDuringASettlementThatSpansCalls`) |
| A receiver reports no settle while a played draw has a ticket sealed inside the wait | `test/Receiver.t.sol` (`test_noSettleIsReportedWhileAPlayedDrawHasATicketSealed`) |
| Opened and sealed tickets mixed rank as a reference ranking of the opened ones does, and a tie inside a bucket goes by ticket id | `test/SealedPicks.t.sol` (the `test_mixedFieldMatchesTheReference_` tests, `test_theTieInsideABucketGoesByTicketId`) |
| In a flat season each draw is sized above the one before, and the last pays the whole pot | `test/Game.t.sol` (`test_everyDrawPaysMoreThanTheOneBefore`, `test_theLastDrawPaysTheWholePotAndWithholdsNothing`, `test_aWholeSeasonDrainsToZero`) |
| The game hands SeasonArc what it claims, and a scaled last prize that rounds to zero is not read as the opening draw | `test/Season.t.sol` (`test_aScaledAnchorThatFloorsToZeroIsNotReadAsTheOpeningDraw`) |
| The walk puts every ticket in the same tier as a brute-force ranking | `test/Ranking.t.sol` (`testFuzz_theWalkAgreesWithTheReference`, `testFuzz_theWalkAgreesWithTheReferenceOnDollarSteps`) |
| Ties: the earlier ticket ranks first; an exact tie across the price goes below | `test/Ranking.t.sol` (`test_withinABucketTheFirstBuyerRanksFirst`, `test_anExactTieAcrossThePriceGoesBelow`) |
| Only the first round at or after the slot settles, and the price agrees with BullsEthCRE's read except where an older phase's round came after the next phase began | `test/Pinned.t.sol` (`test_onlyTheFirstRoundAtOrAfterTheSlotSettles`, `testFuzz_samePriceAsBullsEthCre`) |
| An old aggregator still publishing after a feed upgrade offers no second round, outside the cases of KNOWN_ISSUES 6 | `test/Boundaries.t.sol` (`test_anOldAggregatorStillPublishingIsNotRead`, `test_anAggregatorRetiredBeforeTheSeasonIsNeverRead`, `test_aSwitchAfterTheSlotSettlesOnTheOldAggregatorsRound`) |
| The game is linked to the recorded SeasonArc under every profile, the deploy and the tests place that copy, and the deploy script accepts only its shipping instructions, before sending and on the deployed copy, whatever the metadata trailer | `test/Scripts.t.sol` (`test_theGameRunsTheRecordedSeasonArcUnderEveryProfile`, `test_thePinIgnoresTheMetadataTrailerButNotOneInstruction`, `test_theRecordedSeasonArcCarriesThePinnedInstructions`, `test_theLinkCheckFindsALinkAndRefusesAMissingOrWrongOne`) |
| A whole draw past the shipped cap, up to the contract's ceiling of 1,111,110 tickets, settles with every call under 7M gas and the books balanced (run by hand: `BIG_FIELD=true`, gaslarge profile; on this version 250,000 and 500,000 tickets settled in 103 and 179 calls, 3.54M the heaviest; the ceiling needs more than 7 GB of memory) | `test/gas/BigField.t.sol` |
| Every named variant in VARIANTS.md deploys and settles a draw at its own price size; an hourly agent season runs all 156 draws; the doc and the settings list the same variants | `test/Variants.t.sol` |
| `nextAction` gives the game and its feed with every answer, so the workflow needs no reads of its own for them | `test/Receiver.t.sol` (`test_nextActionReturnsTheGameAndItsFeedWhateverTheAction`) |
| A settle report the game refuses credits earlier winners instead | `test/Receiver.t.sol` (`test_aRefusedSettleCreditsEarlierWinnersInstead`) |
| A settle that fails with no reason (out of gas, say) is not taken for a refusal and credits nothing | `test/Receiver.t.sol` (`test_aSettleThatFailsWithNoReasonStandsAndCreditsNothing`) |
| While the workflow cannot name a round, it credits earlier winners instead when any are due, inside CRE's 15 reads | `test/Receiver.t.sol` (`test_creditDueSaysWhetherACreditReportWouldMoveTheCursor`), `cre/workflow/workflow.test.ts` |
| The workflow tries each settle as a read first: a refusal sends nothing, or a credit when one is due, inside 14 reads; only a revert counts as a refusal, and any other failure still sends the settle | `cre/workflow/workflow.test.ts` (the "trying the settle first" tests) |
| The workflow does not start with the shipped zero receiver address, a gas limit over CRE's quota, or one of zero | `cre/workflow/workflow.test.ts` (the "wiring" tests) |
| The feed's answer bounds are read through its proxy | `test/Pinned.t.sol` (`test_throughAProxyTheAggregatorsMinimumIsRefused`, `test_throughAProxyTheAggregatorsMaximumIsRefused`) |
| A down sequencer stops settlement | `test/Game.t.sol` (`test_aDownSequencerStopsSettlement`, `test_theSequencerGraceIsAFullHour`) |
| The treasury is paid only for draws that run; a small draw is refunded and reopens | `test/Game.t.sol` (`test_escrowIsReleasedOnlyWhenTheDrawResolves`, `test_anUnderfilledDrawIsRefundedAndReopensAsTheSameDraw`) |
| A refunded draw is not a draw played | `test/Game.t.sol` (`test_aCancelledDrawIsNotADrawPlayed`) |
| Free tickets come from the gate, with a paid buy, up to what is due, on their own pick or the paid one, and bring no money; a full field skips them; a refunded draw does not count; a season with free tickets balances and is sized on paid tickets | `test/FreeGate.t.sol` (the `test_gate` tests) |
| A wallet's free tickets are capped at its usual buy, fixed at qualifying, and winners are counted on paid tickets | `test/FreeGate.t.sol` (the `test_usual` tests) |
| The money balances after every step of random seasons with free tickets and paid-only winner counts | `test/InvariantsLateRules.t.sol`, and `test/FreeGate.t.sol` (`InvariantsShippedRulesTest`) |
| In a season of 10,000 wallets, 100 fresh wallets buying only into the last draw get back about $8.19 a $10 ticket, and about $16.29 with no free tickets in the season | `sim/economics.py` (ECONOMICS.md, "Late money", checked by `python3 sim/economics.py --check`) |
| Winners are ranked by distance from the settled price, with no random numbers | `src/BullsTF.sol` (`_walk`; no randomness source is read), and `test/Ranking.t.sol` against a brute-force ranking |
| Anyone can credit a winner, once | `test/Game.t.sol` (`test_settleTicketsCreditsTheOwnerWhoeverCallsItAndOnlyOnce`) |
| A stall close refunds the open draw and shares the pot per ticket, then drains to zero | `test/Stall.t.sol` (`test_theStallRefundsTheOpenDrawAndSweepsThePotPerResolvedTicket`, `test_afterAStallEverythingDrainsToZero`) |
| A full draw cannot be closed early, and a sequencer that does not recover cannot lock the game | `test/Stall.t.sol` (`test_aFullDrawBeforeItsSlotCannotBeClosed`, `test_aSequencerThatNeverRecoversCannotLockTheGame`) |
| Ownership cannot be renounced and moves in two steps | `test/Game.t.sol` (`test_renounceIsDisabledAndTransferTakesTwoSteps`) |
| At the shipped 50%, draw one's tier-three prize is $14.67 at 10,000 wallets; 35% is the lowest opening, to the nearest whole percent, that keeps it above the ticket | `test/Opening.t.sol` (`test_theShippedOpeningKeepsDrawOneAboveTheTicket`) |
| When players only leave, no draw's prize per ticket falls, at any allowed opening | `test/Opening.t.sol` (`testFuzz_playersLeavingDoNotLowerThePrizePerTicket`, `test_aGrowingCrowdDoesNotLowerThePrizePerTicket`) |
| At 50%, a 3% shrink a draw has no draw sized below the one before, a 5% shrink has 8 (none at 35%), and the prize per ticket does not fall | `test/Opening.t.sol` (`test_theShippedOpeningAndAShrinkingCrowd`, `test_theHighestOpeningAShrinkingCrowdAllows`) |
| The constructor refuses a token, feed or library link with no code | `test/Constructor.t.sol` (`test_everyCalledAddressMustHoldCode`) |
| The deploy script ships the right settings on each chain and refuses a wrong feed | `test/Scripts.t.sol` (`test_deployOnBaseShipsBullsETHtf`, `test_deployOnArbitrumShipsBullsBTCtf`, `test_deployOnBaseSepoliaShipsTheDemo`, `test_deployRefusesTheWrongFeedAndOtherChains`); against the live chains, `test/fork/Fork.t.sol` |
| The CRE receiver accepts reports only from its forwarder, for its own chain and the three jobs, and can pin a workflow's owner and ID | `test/Receiver.t.sol` (`test_onlyTheForwarderMaySend`, `test_aReportForAnotherChainIsRefused`, `test_anUnknownActionOrAnOversizeRoundIsRefused`, `test_theWorkflowPinChecksTheIdAndTheOwnerFromTheMetadata`) |
| A whole 30-draw season runs on receiver reports alone, crediting exactly the winners, and no report unbalances the books | `test/Receiver.t.sol` (`test_aWholeSeasonRunsOnReportsAlone`, `testFuzz_anyReportInAnyStateLeavesTheBooksBalanced`) |
| A credit report goes through at every gas limit from the floor to the workflow's 6 million, and one below the floor still credits a ticket; a refunded draw's free tickets are not queued | `test/Receiver.t.sol` (`test_aCreditReportGoesThroughAtEveryGasLimit`, `test_aRefundReportGoesThroughAtEveryGasLimit`, `test_aCreditReportBelowTheFloorStillCreditsOneTicket`, `test_aRefundedDrawsFreeTicketsAreNotQueuedForCrediting`) |
| Behind Chainlink's own forwarder (1.3.0, which checks ERC-165, and 1.2.0) the receiver is delivered to, reads the workflow's ID and owner where the forwarder puts them, and runs a draw to the end; the worst credit report fits CRE's gas limit | `test/Forwarder.t.sol` (`test_aDrawRunsToTheEndThroughChainlinksForwarder`, `test_theWorkflowPinsReadTheRealMetadata`, `test_theOlderForwarderDeliversToo`, `test_theWorstCreditReportFitsThroughTheForwarder`) |
| The keeper script waits while a played draw has tickets sealed, and settles once they are all open or the grace has run | `test/Scripts.t.sol` (`test_theKeeperWaitsForThePicksToBeOpened`) |
| The workflow names the first round at or after the slot within CRE's 15 reads per run | `cre/workflow/workflow.test.ts`, against a brute-force search |
| Breaking the contract and the keeper's crediting rules one rule at a time is caught by the suite: 127 ways, every one caught by a failing test, all run on the final 0.5.0 code | `tools/mutate.py` (result in SECURITY.md) |
| It runs against the real feeds and USDC on each chain | `test/fork/Fork.t.sol` (needs RPC access; run by hand, passed for 0.5.0 on all three chains) |

## What the suite holds the contract to

| Suite | Tests | What it checks |
|---|---:|---|
| `Ranking.t.sol` | 13 | the walk against a brute-force ranking of every ticket, on random fields full of ties and on random one-sided fields (the price above or below every prediction), on one-cent and on one-dollar steps; BullsEthCRE's cutoff rule on every ticket not tied at a cutoff; fields at the floor, at the ceiling, tickets at the ceiling ranked from a price just below it, and a price above it; and the ticket scan's charge of four units a word, pinned by how many calls a 6,250-ticket settlement takes; a deployment with a quarter of the field winning, its counts, tiers and books |
| `Boundaries.t.sol` | 13 | ranking across the 256- and 65,536-bucket edges of the bitmaps, half-step ties, walks spanning calls; the first-slot stall rule; an old aggregator still publishing not read (once, and across eight draws after a switch before the season), a switch after the slot settling on the old round, and the four cases of KNOWN_ISSUES 6 |
| `Pinned.t.sol` | 22 | BullsEthCRE's `_readPinnedPrice`, copied with the slot passed in, beside BullsTF's on 2,000 random feed histories (phase changes, stale rounds, bounds, missing rounds): with the copy's `answeredInRound` check off, the same answer every time except where BullsTF refuses an older phase's round published once the next phase began; an older phase's round counting up to the second before the next phase's first round, and the rule doing nothing with no next phase; and with it on, a difference only where `answeredInRound` is behind the round id; `answeredInRound` behind its id or zero settling; a round the feed does not echo refused; the rule's unit cases; the answer bounds read through a proxy from its aggregator, each fallback (no aggregator, one with no code, an empty or out-of-range return), and a full draw at a bound running on to the stall close |
| `Season.t.sol` | 7 | five seasons against `sim/bulls.py` (one closed by the stall hatch, one with tickets left sealed so tiers fill short and the closing draw sweeps its short tiers), every figure to the unit including the SeasonArc rule each draw was sized by, then every claim made and the contract emptied; a scaled last prize that floors to zero, sized by the arc and not as an opening draw; a draw sized to nothing, refunded and rerun |
| `Opening.t.sol` | 8 | the shipped 50% opening run through the linked library the way the contract calls it: draw one's tier-three prize at 50% and the lowest opening keeping it above the ticket at 10,000 wallets, a steady crowd's climb, a shrinking crowd at 50% and 35%, the highest opening each steady shrink allows (both sides), the prize per ticket when players only leave (fuzzed, any allowed opening) and when the crowd grows, and the two ways winner-count rounding moves a tier's prize per winner |
| `Game.t.sol` | 42 | schedule, buying, a zero seal reusing the last opened pick, escrow, sizing worked by hand, the closing draw, cancelled draws, claims, treasury, ownership, sequencer (down, recovering, unreadable, no start time, a start time ahead), wrong rounds, phase guards before, during and after a season, the demo settings running a draw, a first slot exactly 30 days ahead, a second prize claim refused |
| `Stall.t.sol` | 19 | the stall close, the guard for a full draw before and after its slot, the events of a close and a refund, a late cancellation reaching the sales stop, a rerun filled before the stop still settling and sales reopening, a sequencer that never recovers, the sweep, the residue (including a short one, and a shortfall beyond the beneficiary's share, which pays nothing), a pot smaller than the resolved tickets going whole to the beneficiary, the sales stop, `stalledEpoch` set by the close |
| `Constructor.t.sol` | 6 | every bound one step past its edge, every edge accepted, every shipped setting including the demo, with the winner counts at three field sizes and at 20 tickets, where every tier takes its one-winner floor; a token, feed, sequencer feed or SeasonArc link with no code refused |
| `Scripts.t.sol` | 17 | the deploy script on each chain id, its feed, decimals and sequencer checks, its SeasonArc instruction pin (the recorded copy accepted, placed and linked under every profile, one changed instruction refused, a different metadata trailer accepted), and its SeasonArc link check, code already at SeasonArc's address checked before anything is sent, and placing refused without the deterministic deployer; the keeper finding the round, settling with a hand-picked round across a feed upgrade, crediting only what is due, waiting while tickets are sealed until they are opened or the grace has run, and doing nothing before the start or after the end |
| `Receiver.t.sol` | 32 | the CRE receiver with a pretend forwarder: who may send, the chain and action checks, the workflow pin and who may set it, what is due (a settle due at the slot, a round needed from the minimum field of paid tickets, a credit due while a settle waits), a refused settle crediting earlier winners instead, a failure with no reason standing, a settlement over several calls, a cancelled draw refunded, the credit cursor stopping at an open draw, a stranger crediting first, a whole 30-draw season on reports, the worst credit report's gas, a credit report and a refund report going through at every gas limit from the floor to the workflow's 6 million, a report below the gas floor still crediting one ticket, a refunded draw's free tickets passed over, a played draw nobody opened needing no round, and random reports against the books |
| `Forwarder.t.sol` | 7 | the receiver behind Chainlink's KeystoneForwarder with signed reports: a whole draw, the 64 bytes of metadata it hands over, the workflow pins against them, a receiver without ERC-165 refused, a report not delivered twice, the older 1.2.0 forwarder, and the worst credit report's gas with storage cold |
| `FastSeason.t.sol` | 12 | the fast settings against the constructor (every season length the script allows), a six-draw season on the three-hour clock run by reports, the stall close at 14 hours, the deploy, start and play steps, and a 14-draw season whose play step opens the free tickets its buys bring |
| `Invariants.t.sol` | 2 | a random campaign of 9,600 calls, weighted so that silence and the stall close are one call in forty-seven each, with sealed buys left for the keeper and the keeper opening all, some or none of them, and buys with a zero seal, and 24 structured seasons in which one draw in nine is bought sealed only and opened a few tickets at a time or not at all (tiers left short, draws cancelled), with the properties below after every step and any arithmetic panic a failure |
| `FreeGate.t.sol` | 24 | free tickets: the gate opening, rising by step and stopping at the maximum; a paid ticket in the draw needed; no more than due; a fresh wallet getting none; a refunded draw not counting; a season with free tickets balancing and sized on paid tickets; free tickets bringing no money; a free ticket on its own pick or the paid one, and none past a full field; the settings' bounds; the usual buy fixed at qualifying, rounded down, a refunded qualifying draw taken off, the maximum binding below it, no free ticket once picks close, winners counted on paid tickets, and a paid ticket bought in the open bringing its free ticket sealed apart or in the open on the paid pick; and the late-rules invariant campaign under two more rule sets, the shipped one included |
| `SealedPicks.t.sol` | 30 | a sealed ticket with no pick until opened, a wrong secret or prediction not opening it, only the buyer opening before picks close and anyone after, a second opening skipped, no opening once settlement starts or while a settlement spans calls, a zero seal buying in the open at the last opened pick (a later sealed pick not losing it to an earlier ticket), the settlement waiting for the opening and its grace, a fully opened draw settling at its slot, a draw nobody opened refunded, an unopened ticket counted in the field and losing, short tiers returning their money to the pot and in the last draw swept over the season's tickets, opened and sealed tickets mixed against a reference ranking, a tie inside a bucket by ticket id, a sparse opened field, and a short draw moving the next draw's size only by what it returned; a buy naming a settled, refunded or later epoch refused, and a lock over the limit refused, for the paid ticket and the free; opening lists of different lengths refused |
| `InvariantsLateRules.t.sol` | 3 | the invariant campaign with buys that set their own free pick among the random calls, under a gate of 11 draws and one free ticket, and its structured seasons |
| `Variants.t.sol` | 4 | every variant VARIANTS.md names deploying and settling a draw at its own price size, an hourly agent season running all its draws, the ETH and BTC variants against their deployment settings, and the doc naming every variant |
| `fork/Fork.t.sol` | 3 | the shipped addresses, the pinned read and the aggregator's real bounds against Base, Arbitrum One and Base Sepolia (needs RPC; run by hand, passed for 0.5.0) |
| `gas/` | 22 | GAS.md's figures, under their own profiles (outside them forge reports each gas suite as one skipped test); at the field cap, every ticket's tier read back against the winner counts, and the books; the field-cap cases again with a quarter of the field winning |

The deploy script (0.4.2) has also been run with `--broadcast` against a local chain started as
Base (8453) and as Base Sepolia (84532), with stand-in contracts at the shipped feed, token and
sequencer addresses: the script placed the recorded SeasonArc through the CREATE2 deployer at
`0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1` (1,310 bytes, codehash `0x8e11285b…89c7`), its build
and link checks passed, and the game deployed in the same broadcast. Two more runs on the Base
Sepolia copy: with the code read from Base Sepolia already at that address, the script left it in
place and linked to it; with other code planted there, it stopped before sending anything ("the
code already at SeasonArc's address is not the shipping build"). That checks the script and the
link, not the real feeds (KNOWN_ISSUES 2).

The full list of what each test asserts is in its file; every test name says what it checks. The
suite passes under the default profile, which compiles with the shipping settings, and under the
test profile (optimizer off). Two tests hold a credit report's gas to the workflow's 6 million
(`test_theWorstCreditReportStaysInsideTheTransactionGasLimit`,
`test_theWorstCreditReportFitsThroughTheForwarder`) only under the default profile: code built
without the optimizer costs more gas.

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

`tools/mutate.py` makes 127 copies of the game, the keeper receiver or the settle script, each with
one rule broken (a comparison flipped, a bound moved by one, a line removed), and runs the suite on
each. Only a failing test counts as a kill. A mutant the suite passes is a gap in the tests or a
change that does not alter behaviour. A mutant that runs out of time, whose run ends in an error
without a failing test, or that does not compile, is reported as such and not counted as killed, and
so is one whose only failures are in a fixture's `setUp`.

Result for 0.5.0: all 127 mutants were run on the final 0.5.0 code, and all are killed by a failing
test. In earlier runs on 0.5.0, two first passed the suite. Removing tier three's one-winner floor
changed nothing at the shipped minimum fields, and a field of 20 is now tested in
`test/Constructor.t.sol`. Charging the ticket scan one work unit a word instead of four changes only
gas; until now only the 111,111-ticket gas test (`test/gas/GasLarge.t.sol`, gaslarge profile) caught
it. `test_theScanIsChargedFourUnitsAWord` in `test/Ranking.t.sol` now does in the ordinary suite: a
6,250-ticket settlement must take the settle call and exactly two more, which a charge of one, three
or five a word does not. A mutant that capped free tickets at the paid tickets held survived, and
was dropped with the line it changed: free tickets come one with each paid buy, so the cap moved no
ticket.

These runs used the test profile, one test file and one mutant at a time, because compiling the
whole tree at once ran out of memory on a 7 GB machine. Each mutant ran against the test files in
a fixed order, stopping at the first that failed; a file that ran past its time limit was noted and
the run went on to the next file. The invariant campaigns were left out, since every mutant failed
a test before reaching them. On 0.4.2 the runs used the default profile and the full suite.

Runs on 0.3.6 to 0.5.0 showed where the tests had been loose, and each gap was closed with a test:

- tier three's one-winner floor: no test used a field small enough to need it; a field of 20
  now does (0.5.0);
- the ticket scan's charge per word: only the 111,111-ticket gas test noticed a change; a 6,250-ticket
  settlement whose call count depends on it now does (0.5.0);
- a refunded draw's free tickets sent for crediting by the settle script: the receiver's test
  covered that rule and no test covered the script's; one now does (0.4.2);
- opening a ticket while a settlement spanned calls: the only test of that guard finished the
  walk first, so it checked the older-draw refusal instead; a test now opens between two
  settlement calls, where the ticket would be filed into a walk already counting (0.5.0);
- a search among vacated positions left out of the walk budget (0.4.1), free tickets above the
  maximum, free tickets claimed after picks close and the late-price lines on a 10-draw
  deployment (0.4.0): gaps in rules 0.5.0 has since removed, each closed with a test at the time;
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
| `uint32(prediction)` | at most `MAX_PREDICTION`, at most 2**28 (constructor, `reveal`; a zero seal reuses an opened one) |
| `uint32` ticket counts | at most `MAX_FIELD`, at most 1,111,110 (constructor) |
| `uint32(id)`, `uint32(ticketCount + 1)` ticket ids | `ticketCount` grows by at most `MAX_FIELD` an epoch, so passing 2**32 takes about 3,866 full epochs at the contract's ceiling, over 4 billion tickets bought; a season has at most 156 draws, but draws refunded and rerun add epochs, so this is a bound by cost, not a check |
| `uint32(taken)` free tickets taken | at most `FREE_MAX`, at most 100 (constructor) |
| `uint64(paid)` | `TICKET_PRICE` or zero, at most a third of `type(uint64).max` (constructor) |
| `uint128(price)` settled | refused above `type(uint128).max` (`settleDraw`) |
| `uint64(b)` boundary bucket | an occupied bucket, at most `MAX_PREDICTION` |
| `uint32(k - placed)`, `uint32(cnt)` | at most the field |
| `uint256(answer)` | refused unless positive (`_readPinnedPrice`) |
| `address(uint160(word))` | used only when `word` is at most `type(uint160).max` (`_boundsSource`) |
| `int192(v)` | used only to test the range: a value that changes under it is read as absent (`_readInt192`) |
| `uint80((next << 64) \| 1)` round id | `next` is refused above `type(uint16).max` on the line before, so the value fits 80 bits (`_nextPhaseStart`) |
