# Changelog

Code changes only, newest first: each entry is what was wrong and what fixed it. Changes to
NatSpec, comments and documentation are collected in one section at the end.

## 0.5.0

Sealed picks. Free tickets come with the buy; pick changes and the late-entry price are gone.

- **Every pick was public while picks were open.** PROBLEM: `buyTicket(prediction)` put the
  prediction on chain at once, so a later buyer could read the field and place around it. SOLUTION:
  `buyTicket(epoch, sealedPicks, locked, freeSeal, freeLocked)` stores keccak256(abi.encode(buyer,
  prediction, secret)) and puts `locked` (the prediction and secret encrypted to a drand round) in
  the event, unread. `reveal` opens tickets: the buyer at any time, anyone once picks close. A
  ticket still sealed when settlement starts stays in the field and cannot win. A zero seal buys in
  the open on the wallet's last opened paid pick.
- **A buy that landed late was taken into the next draw.** PROBLEM: a buy carried no draw, so one
  mined after its draw had settled or been refunded went into the next draw, playing a prediction
  made for the earlier slot under a lock already open, readable by anyone while that draw sold.
  SOLUTION: the buy names its epoch and reverts `PicksClosed` unless it is the open one.
- **A buy's lock had no size limit.** PROBLEM: `locked` went into the event at any length, and the
  opener reads every lock of a draw. SOLUTION: `locked` and `freeLocked` over `MAX_LOCK_BYTES`
  (1,024; a lock from `lock.mjs` is 641) revert `LockTooLong`.
- **A draw could be settled part-way through the opening.** PROBLEM: once the slot passed, anyone
  could settle while the keeper was still opening tickets, and every ticket not yet opened lost.
  SOLUTION: until every ticket is open, settlement waits `REVEAL_GRACE` past the slot, a new deploy
  setting (one hour as shipped). A draw with no opened ticket is cancelled
  and refunded.
- **A tier could be owed to tickets nobody opened.** PROBLEM: winner counts come from the paid field,
  sealed tickets included. SOLUTION: a tier that fills short pays the winners found; what it did not
  pay goes back to the pot, and `DrawResolved` reports the winners found.
- **In the last draw, short tiers went to the beneficiary.** PROBLEM: with no later draw, the unpaid
  share of a short tier was left in the pot and swept to the beneficiary; scaling it up to the
  winners found instead would hand the closing pot to one opened ticket whenever the opener failed.
  SOLUTION: it is swept over every paid ticket of the season, the stall close's per-ticket claim
  (`claimSweep`); the winners found keep their tier's prize, and only rounding is left.
- **A free-ticket cap that could no longer bind.** PROBLEM: `freeTicketsFor` capped a wallet's free
  tickets at its paid tickets held in the draw, but a buy brings at most one free ticket, so the cap
  changed no ticket and only understated what the view reported. SOLUTION: the line is removed; a
  wallet still holds no more free tickets in a draw than paid ones.
- **A long opening wait could cost the season a slot every draw.** PROBLEM: the constructor only
  held the wait under the draw interval, so a wait that did not leave the cutoff and a buying
  window inside the interval let one sealed ticket a draw push every next draw a whole interval
  later. SOLUTION: the wait, the cutoff and the window together must fit inside the interval.
- **Tickets were filed into price buckets at the buy.** PROBLEM: a sealed pick has no price until it
  is opened, and the stored positions needed the departure cap and its search. SOLUTION: tickets
  are filed when opened; each tier line records its bucket and the highest ticket id inside the
  line, found by a scan of the draw's ticket ids (four work units for every eight tickets). Ties go by
  ticket id, which is buying order. `ScanIncomplete` guards the scan. `MAX_DEPARTURES`,
  `VACATED_PER_UNIT` and `DeparturesFull` are removed.
- **Free tickets needed a second transaction.** PROBLEM: a qualified wallet had to call
  `claimFreeTickets` after buying. SOLUTION: the free ticket comes in the same call as the paid
  one, sealed with `freeSeal` or on the paid ticket's seal, and ranks right after it. A buy that
  fills the field brings none. `claimFreeTickets`, `FreeNotAllowed` and `FreeTicketsClaimed` are
  removed.
- **Pick changes are removed.** PROBLEM: a changed pick needed its own place in the tie order and a
  cap on departures, and a sealed pick already hides it until picks close. SOLUTION: `changePick`,
  `PickChanged` and `PickNotChangeable` are removed; a pick cannot be changed once bought.
- **Winner counts rounded up.** PROBLEM: one extra ticket past a whole hundred added a tier-one
  winner and roughly halved each tier-one prize. SOLUTION: each tier's share is rounded down, with
  at least one winner in each tier.
- **The late-entry price was a setting the shipped games left off.** PROBLEM: it kept three
  immutables and their constructor checks for a rule no deployment used. SOLUTION: removed;
  `quoteTicket` returns the ticket price.
- **Nothing opened sealed picks but their buyers.** PROBLEM: the keeper script and the CRE
  workflow settle and credit but do not open, so a draw whose buyers left their tickets sealed waited
  the grace and was cancelled. SOLUTION: `script/opener` makes a buy's seal and drand lock
  (`lock.mjs`) and opens a draw's sealed tickets once picks close (`open.mjs`), in batches of 100,
  leaving out any lock that does not match its seal so one bad ticket cannot revert a batch.
- **The opener could not read a draw through Base Sepolia's public node.** PROBLEM: it read events
  in 9,000-block ranges from a block given by hand, and that node refuses more than 200, so it
  stopped before opening anything. SOLUTION: `script/opener/logs.mjs` reads in windows the node
  accepts, halving a refused one from 2,000 blocks and retrying a request turned away for its rate,
  and the opener starts from the draw's `EpochOpened` block.
- **Winners could be at most a tenth of the field.** PROBLEM: the constructor refused tier
  shares adding to more than a tenth, so a deployment could not choose more winners with smaller
  prizes. SOLUTION: the ceiling is a quarter; the shipped settings stay at a tenth. Tested at
  exactly a quarter and one step over, a draw of 400 tickets with a quarter winning, and settlement
  gas at the field cap with a quarter winning (KNOWN_ISSUES 28).
- **The play page could not buy on 0.5.0.** PROBLEM: it bought with a public pick, and changed
  picks and claimed free tickets through calls 0.5.0 removed. SOLUTION: its Base Sepolia side seals
  the pick in the browser (a fresh random secret, and a drand lock made with tlock-js bundled into
  the page), buys naming the epoch, and reads opened picks from `PicksRevealed`. Once picks close, while
  tickets are still sealed, it offers to open the player's own tickets and everyone's, decrypting
  each lock as the opener does, so any player can stand in for the keeper. Its practice season
  still plays the 0.4.2 rules.
- **The opener sent nothing until every lock was decrypted, and opened draws due a refund.**
  PROBLEM: on a short pace minutes of the opening window passed before the first ticket was open,
  and a draw under the minimum field had its picks opened and published for nothing. SOLUTION: each
  batch of 100 is sent as soon as it is full, and a draw under the minimum field is left alone.
  `lock.mjs` takes its margin past the close as an argument (KNOWN_ISSUES 9), and the opener moves
  to ethers 6.17.0 with `ws` 8.23.0.
- **The opener stopped when a public node turned it away for its request rate.** PROBLEM: on Base
  Sepolia's own node (25 requests a second) the check of each ticket's pick ran past the limit and
  the script stopped with an error before opening anything; found on the first 0.5.0 season on
  Base Sepolia. SOLUTION: the opener's provider sends one request at a time, spaced apart, sends a
  request turned away for its rate again after a pause, and reads the network once.
- **The receiver asked for a round a draw did not need.** PROBLEM: for a played draw with no ticket
  opened, `nextAction` reported `needsRound`, but `settleDraw` cancels that draw without a round, so
  a silent feed held up its refund. SOLUTION: a round is needed only when a ticket was opened, as
  the keeper script already had it.
- **The fast season's `play()` left free tickets sealed.** PROBLEM: it opened only the paid tickets,
  so past the free-ticket gate each draw waited the whole grace and its free tickets could not win.
  SOLUTION: the free ticket a buy brings is opened with it.
- **The keeper script tried to settle while tickets were being opened.** PROBLEM:
  `script/Settle.s.sol` sent `settleDraw` once the slot passed, which the game refuses inside the
  grace. SOLUTION: it waits, and says until when, while a played draw has tickets still sealed.
- **Tests.** `test/SealedPicks.t.sol` (30) covers sealing, opening, the opening wait, short tiers, a
  buy naming a draw that is not open, the lock limit and opening lists of different lengths; the
  invariant campaign leaves tickets sealed and opens all, some or none of them; `sim/bulls.py`
  models unopened tickets and `test/Season.t.sol` replays a fifth season with short tiers;
  `test/Scripts.t.sol` tests the keeper script's wait; `test/Constructor.t.sol` tests a field small
  enough to need tier three's floor; `test/Receiver.t.sol` a draw nobody opened;
  `test/FastSeason.t.sol` a season long enough for free tickets; `test/Game.t.sol` a pick of zero
  refused when opened; `test/FreeGate.t.sol` a paid ticket bought in the open past the gate, its
  free ticket sealed apart or on the paid pick; `script/opener/test.mjs` the log reader against a
  200-block limit; `test/PickChange.t.sol` is removed with pick changes.
- Interface: the buy calls as above; new `reveal`, `pickOf`, `revealedIn`, `REVEAL_GRACE`,
  `PicksRevealed`, `MAX_LOCK_BYTES` and the errors `BadReveal` and `LockTooLong`; `Timings` gains
  `revealGrace`; `Economics` loses the three late-price fields; `tickets()` drops `pos` and
  `bucket`; `players()` adds `lastPickId` and its `lastBucket` is a uint32 (was uint64);
  `lastFreeEpoch()` and `pickChanged()` are removed; `boundaries()` returns ticket ids;
  `TicketBought` carries the seal and `locked`; `sweepRate` and `claimSweep` also serve the last
  draw's short tiers. The keeper receiver reads the new `tickets()` and reports no settle during the
  opening wait; `script/Settle.s.sol` waits with it; `cre/script/FastSeason.s.sol` buys sealed and
  opens its own picks. The contract is 23,695 runtime bytes (22,497 before).

## 0.4.2

After a separate AI review of 0.4.1 (not an outside audit). The game's source changed in one line.

- **A credit report could collect more than it could pay.** PROBLEM: the receiver's scan kept
  2 million gas back whatever it had found, but crediting 100 winners never credited before costs
  about 3.1 million, so a report sent with roughly 3.1 to 4.5 million gas failed as a whole with the
  cursor unmoved, and failed the same way every run. The shipped 6 million sat above that band.
  SOLUTION: the scan keeps back `SCAN_GAS_FLOOR` (300,000) plus `CREDIT_GAS_EACH` (40,000) for
  every ticket it has found; a report goes through at every limit from 300,000 to 6 million.
- **Changing a free ticket's pick moved the wallet's last pick.** PROBLEM: claiming a free ticket
  left the last pick alone but changing its pick replaced it, so a later `buyTicket(0)` could use
  a free ticket's prediction. SOLUTION: only a paid ticket's change sets the last pick.
- **The deploy script checked code already at SeasonArc's address only after deploying the game.**
  PROBLEM: `place` leaves code already at the address alone, and the check that it is the
  shipping build ran after the game was created, so a run with `--skip-simulation` could deploy a
  game linked to other code before reverting. SOLUTION: `_checkBuild` refuses such code before
  anything is sent.
- **The play page gave no way to check its transactions on the chain.** PROBLEM: the activity log
  showed transaction hashes as plain text and the game address was cut short. SOLUTION: each
  transaction, the message after it lands and the game address link to Basescan.
- **The play page's draws table showed prizes each but not how a draw was sized.** PROBLEM: it gave
  no tier pools, no total paid and nothing of what SeasonArc sized it at. SOLUTION: each draw now
  shows each tier's pool and winners, the total paid, and SeasonArc's amount with the rule that set
  it. The page also
  opens on the current test season's addresses with its dates in UK time, adds a Your season card
  and announces its messages to screen readers.
- **The play page could read none of an older season's records.** PROBLEM: when its search for the
  game's deploy block hit a failed read, it fell back to the last 200,000 blocks, and a season older
  than that showed empty tables. SOLUTION: the season set in the page carries its deploy block, a
  failed read is retried twice, and a failed search starts from the last block known to be before
  the game.
- **The settle script's free-ticket rule had no test.** PROBLEM: a deliberate break making
  `Settle.s.sol` send a refunded draw's free tickets for crediting passed the suite (it moves no
  money; the receiver's version of the rule was tested). SOLUTION: a matching test in
  `Scripts.t.sol`.
- Interface: new `CREDIT_GAS_EACH` on the receiver; `SCAN_GAS_FLOOR` is 300,000 (2,000,000 before).
  The contract is 22,497 runtime bytes (22,481 before).

## 0.4.1

The game's source changed, after a separate AI review of 0.4.0.

- **Changed picks could stall the keeper's crediting.** PROBLEM: ranking a ticket read every
  position vacated in its bucket, about 1.6 million gas a ticket at the 1,000-departure limit, so
  a CRE credit report of 100 such tickets could not fit its gas and the keeper's cursor would stop
  there. SOLUTION: the walk turns each tier line into a position once per draw, searching the
  vacated positions in memory (`_positionOfRank`), and `tierOf` compares positions directly:
  crediting such a ticket costs about 12,000 gas, and a credit report of 100 about 3.9 million.
  The search is charged to the walk's work budget (`VACATED_PER_UNIT`), and a bucket whose search
  does not fit in what a call has left goes to the next call: with three tier lines among 1,000
  vacated positions, the heaviest settlement call measured was about 3.0 million gas, and 5.8
  million where the bucket came late in a long scan.
- **A credit report sent short of gas could fail without moving.** PROBLEM: the CRE receiver's
  credit scan looked at 100 tickets whatever gas it had, so a report sent with too little failed as
  a whole. SOLUTION: the scan stops once `SCAN_GAS_FLOOR` (2 million) is all that is left, credits
  what it found and moves the cursor that far.
- **The keepers queued refunded free tickets.** PROBLEM: in a refunded draw the receiver and
  `script/Settle.s.sol` queued every ticket for crediting, free ones included, which are owed
  nothing. SOLUTION: both queue a refunded ticket only if it paid.
- **A repeat buy after a changed pick used the old prediction.** PROBLEM: `buyTicket(0)` repeats
  the wallet's last prediction, which `changePick` left as it was. SOLUTION: `changePick` records
  the new prediction as the wallet's last.
- **SeasonArc's build could change with an unrelated file.** PROBLEM: the same SeasonArc source
  compiled to 1,464 bytes instead of the shipping 1,310 once the keeper receiver changed (it sorts
  before the library in the compile), so the deploy script refused this tree's build.
  SOLUTION: the game is linked to the shipping copy's address in `foundry.toml`, and
  `BullsSettings.deploy` places the recorded copy there (`script/SeasonArcCopy.sol`) when the
  chain lacks it, for the deploy and for every test; the deploy script checks that copy's
  instructions and the link.
- Interface: new `VACATED_PER_UNIT` on the game and `SCAN_GAS_FLOOR` on the receiver. The contract
  is 22,481 runtime bytes (21,553 before).

## 0.4.0

The game's source changed: free tickets for wallets that keep playing, changing a pick, and a 50%
opening with no late-entry price in the shipped settings. Base Sepolia seasons 7 to 9 ran these
rules on a copy of the contract (SEPOLIA_TESTS.md).

- **Late money could out-earn the wallets that played all season.** PROBLEM: prizes rise across a
  season, so a wallet buying only the late draws got more back per $1 than one that played every
  draw, and the 2.25x late-entry price held a 1% raid on draw 30 to a loss only while the crowd fell
  no more than 15% from draw 21 (KNOWN_ISSUES 11). SOLUTION: free tickets. A wallet that has played
  `FREE_FROM` draws that ran, holding a paid ticket in the open draw, may claim free tickets in it
  once (`claimFreeTickets`), each on its own prediction, up to `freeTicketsFor`: one, and one more
  every `FREE_STEP` draws past the gate, at most `FREE_MAX`, never more than its usual buy (its
  tickets over its first `FREE_FROM` draws played, over `FREE_FROM`, fixed from then on) or the paid
  tickets it holds in the draw. Shipped: 11 draws, at most 20, no step (with no step a qualified
  wallet gets the maximum at once, held to its usual buy, so a wallet buying one ticket a draw
  gets one free ticket a draw). The late-entry price stays a setting and ships off.
- **A free ticket must not move money.** PROBLEM: a ticket counted for sizing or winner numbers
  without paying would stretch a draw's size, its winner count and the stall sweep. SOLUTION: the
  minimum field, income, anchor, winner counts, the stall guard and the sweep count paid tickets
  only; a free ticket is ranked, pays nothing and is refunded nothing (`Epoch.free`,
  `freeTicketsIn`).
- **A prediction could not be changed once bought.** PROBLEM: a player who changed their mind had to
  buy again. SOLUTION: `changePick` changes a ticket's prediction once, by its owner, before picks
  close; the ticket keeps what it paid and goes behind every ticket already at its new prediction,
  and the place it left is skipped in ranking.
- **The climb made the late draws the ones to buy.** PROBLEM: at a 35% opening the closing draw was
  about 7.1 times draw one at a steady crowd. SOLUTION: the shipped opening is 50%, the contract's
  highest: about 4.1 times. A crowd shrinking 5% a draw now has 8 draws sized below the one before
  (none at 35%); in our runs the prize per paid ticket did not fall.
- **The keepers counted free tickets towards the minimum field.** PROBLEM: the CRE receiver's
  `nextAction` and `script/Settle.s.sol` compared every ticket in the draw with `MIN_FIELD`, so a
  draw short of paid tickets but over the minimum with free ones would wait for a feed round it does
  not need. SOLUTION: both take the draw's free tickets off first.
- **Enough changed picks could make a prize unpayable.** PROBLEM: ranking a ticket reads every
  position vacated in its bucket, so about 10,000 picks moved away from one prediction would make
  crediting a ticket there cost more than a transaction's gas limit, and its prize would stay stuck.
  SOLUTION: `MAX_DEPARTURES` (1,000) picks at most may leave one prediction in a draw
  (`DeparturesFull`); crediting at the limit costs about 1.6 million gas.
- **Two free-ticket rules had no test of their own.** PROBLEM: the mutation check found that
  removing the free-ticket maximum, or the picks-closed check on claims, failed no test. SOLUTION:
  `test/FreeGate.t.sol` tests the maximum binding below the step and a usual buy, and a claim at and
  just before the cutoff.
- Interface: the constructor takes `FreeRules`; `players()` has an eighth field, `qualTickets`,
  before `unclaimed`; new `FREE_MAX`, `FREE_FROM`, `FREE_STEP`, `lastFreeEpoch`, `pickChanged`,
  `freeTicketsFor`, `freeTicketsIn`, events `FreeTicketsClaimed` and `PickChanged`, errors
  `FreeNotAllowed` and `PickNotChangeable`. The play page claims free tickets and changes picks,
  and its practice season plays the new settings with free tickets. The contract is 21,553 runtime
  bytes (18,930 before).
- **The play page stalled behind a slow wallet connection and lost two features.** PROBLEM: it read
  the game through the wallet's node, which some wallets limit, so it could hang after connecting;
  a reload needed Connect again and re-read every ticket; the chart's crosshair and click-to-pick
  were missing. SOLUTION: reads go through a public Base Sepolia node and the wallet only signs; the
  page reconnects on reload when the wallet has already allowed it and keeps the tickets it has read
  in the browser; the crosshair and click-to-pick are back; the "Your ticket price" tile, which showed
  the same price for everyone, shows your tickets and what you paid, this draw and this season. A
  prediction is tidied to dollars and cents as it is typed, and one far from ETH now asks "did you
  mean...?" before it is sent; the chart's crosshair reads the minute under the pointer and draws
  before the slower tables. The game's source is unchanged.

## 0.3.16

The game's source is unchanged; the play page changed.

- **The leaderboards ranked wallets by winnings alone.** PROBLEM: a wallet that won $39 on $33
  spent looked like a runaway winner when it was a 19% gain, and a wallet that bought many tickets
  looked better than one that bought few. SOLUTION: every board, in the practice season and
  against a live game, now shows what each wallet spent, its profit (won less spent) and its return
  on what it spent, and has a Profit tab. Money paid into a draw that is then refunded is taken back
  off what a wallet spent.

## 0.3.15

The game's source is unchanged; the play page changed.

- **The play page could not read a game through Base Sepolia's public node.** PROBLEM: it read
  ticket records in ranges of 9,000 blocks, halving on a refusal down to 500, and that node
  accepts 200 at most, so the page stopped with "could not coalesce error". SOLUTION: ranges start
  at 2,000 and halve down to 100 blocks, and the size that worked is kept for later reads.
- **The page told players picks close a day before the draw whatever the game's setting.**
  PROBLEM: the text was fixed, and the hourly variant closes picks 20 minutes before. SOLUTION: the
  page works the time out from the game (`picksCloseAt` and the draw's slot).
- **Players could not see the price they were predicting, or how many others had played.**
  PROBLEM: the page showed neither. SOLUTION: a card with the game's own Chainlink price, its
  change since the last settled draw, and a chart of the feed's updates over about the last three
  hours with the picks-close and draw times marked, refreshed every 15 seconds; the draw tile
  counts the players as well as the tickets. Players' picks are still not shown before a draw.

## 0.3.14

The game's source is unchanged; the deploy script, one variant's settings, a fork test and the
docs changed.

- **The deploy script could not deploy to Base.** PROBLEM: it read the feed and the sequencer
  feed in forge's local EVM, which follows the paris build setting, and Base's ETH/USD feed code
  now uses newer instructions, so the run stopped with `NotActivated` before anything was sent.
  SOLUTION: those reads go through the chain's node (`eth_call`), and the game's bytecode stays
  paris; `test/fork/Fork.t.sol` now runs the script's checks and deployment on Base, Arbitrum One
  and Base Sepolia.
- **The hourly agent variant's picks closed 10 minutes before the draw.** PROBLEM: a short cutoff
  for automated players. SOLUTION: picks close 20 minutes before (`script/BullsSettings.sol`), with
  the shortest buying window cut from 30 to 20 minutes so the keeper keeps 20 minutes to settle.

## 0.3.13

The game's source is unchanged; the settings script, a test, a model and the docs changed.

- **The three-hourly agent cap was more than the keeper could credit with room to spare.**
  PROBLEM: 5,000 tickets is 83% of the about 6,000 a keeper running every 3 minutes credits in
  three hours. SOLUTION: 4,500 (75%), the same margin as the other paces; OPERATIONS, "Choosing a
  field cap", gives the rule.
- **Nothing in the repo measured a draw above the shipped cap.** PROBLEM: the contract accepts a
  cap up to 1,111,110, but the largest field measured was 111,111. SOLUTION: `test/gas/BigField.t.sol`
  settles whole draws of 250,000, 500,000 and 1,111,110 tickets, and 555,555 each on its own cent,
  run by hand; `sim/field_cap.py` models a season at any cap.

## 0.3.12

The game's source is unchanged; the settings script, the tests and the two pages changed.

- **The other assets and chains were named only in passing.** PROBLEM: the contract takes any
  8-decimal Chainlink feed, price step and timing at deploy, but only ETH on Base and BTC on
  Arbitrum One had settings, so nothing showed the rest worked. SOLUTION: `script/BullsSettings.sol`
  holds twelve named variants (crypto, gold, stocks and ETFs weekly, and hourly and three-hourly
  agent paces with a $1 ticket), listed in VARIANTS.md; `test/Variants.t.sol` deploys each and
  settles a draw at its price size, runs a whole hourly season, and checks the file and the
  settings name the same variants.
- **The pages overstated what a draw paid.** PROBLEM: the Season Lab's "Whole draw, paid out" and
  the play page's practice "paid" figures showed the sized amount, which includes the 10% reseed
  that goes back to the pot. SOLUTION: the Lab labels it "Whole draw, sized"; the play page shows
  the prizes credited.
- **The Season Lab's late-price note was fixed text.** PROBLEM: it gave draw 21 and 10 draws
  played, right only for a 30-draw season. SOLUTION: worked out from the season-length dial with
  the contract's rule.

## 0.3.11

The game's source is unchanged; the CRE receiver and workflow changed.

- **The round search reached only 15 rounds back.** PROBLEM: 0.3.10 shortened it to make room
  for the trial settle. A feed publishes fastest in a sharp price move, so a slot out of reach
  (settled by hand) became likely in exactly the draws that matter. SOLUTION: the receiver stores
  the game's feed at deploy and `nextAction` returns the game and the feed with every answer,
  saving the workflow two reads; the search reaches 31 rounds back again, 14 reads at most.
- **A trial that failed for an unknown reason was taken as a refusal.** PROBLEM: only a message
  containing "out of gas" counted as accepted, and CRE's wording is unconfirmed; any other
  wording for a non-refusal left the draw waiting. SOLUTION: only a message saying the call
  reverted counts as a refusal; any other failure sends the settle, at worst a failed
  transaction. The full message is logged.

## 0.3.10

The game's source is unchanged; the CRE workflow changed, and the receiver's NatSpec.

- **A draw the game would not settle cost a failed transaction every run.** PROBLEM: once no earlier
  winners were left to credit, each run's settle report failed until the stall close, about 20
  failed transactions an hour at a three-minute schedule. SOLUTION: it first makes the `settleDraw` call as a read; on a refusal it
  credits earlier winners when any are due and otherwise sends nothing. A trial that runs out of
  gas still sends the settle. To fit the extra read inside CRE's 15, the round search reaches 15
  rounds back instead of 31 (14 reads at most); further back is settled by hand, as before.
- **The workflow would start with the placeholder receiver.** PROBLEM: the shipped config holds
  the zero address, and nothing stopped a run sending reports there; gas limits were not checked.
  SOLUTION: the config is refused while the receiver is zero or not an address, and while a gas
  limit is zero, over CRE's 10 million, or not a whole number.
- **A reply without the receiver's outcome was logged as done.** PROBLEM: the forwarder's
  transaction can succeed while the receiver reverts, and a reply with no receiver status was
  logged as "Sent". SOLUTION: the log says the outcome was not reported.

## 0.3.9

The game's source and the CRE receiver are unchanged; the build settings, the deploy script and
the play page changed.

- **The same source built on another machine gave other code.** PROBLEM: forge added import paths
  it found on the machine, they were recorded in each contract's metadata, and so SeasonArc's code
  hash and address could differ from one build to the next. SOLUTION: `foundry.toml` sets
  `auto_detect_remappings = false`, keeping only the listed remappings; SeasonArc is placed at
  `0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1` in folders and forge versions tested, and the
  shipping-settings test checks the build against the recorded copy, trailer and address included.
- **The deploy's refusal pointed at the wrong cause.** PROBLEM: refusing a SeasonArc build, the
  script said to run `forge clean`, which cannot fix other compiler settings or another library.
  SOLUTION: it says the instructions are not the pinned ones and to build with the shipping settings.
- **The play page ran its wallet library unchecked.** PROBLEM: ethers was loaded from cdnjs, then
  jsDelivr, with nothing to show the file was the published one, so a changed copy could change
  what a wallet was asked to sign. SOLUTION: it loads from jsDelivr only, with an integrity hash of
  ethers 6.13.4's published file, and the browser refuses any other copy.
- **Practice mode gave no times.** PROBLEM: the play page's practice season showed a price to
  predict from but not when picks close or when the draw is, so a player could not judge how far
  the price might move. SOLUTION: it shows a simulated calendar as the game ships (a draw every 72
  hours, picks closing 24 hours before), with both times on the prediction card and the draw card.
  In both modes the price now is shown once, beside the prediction's distance from it in %, and
  two arrows move the prediction 0.1% a tap; typing a price updates the %.

## 0.3.8

The game contract and the CRE receiver are unchanged; the deploy script and its tests changed.

- **The deploy pinned SeasonArc's address, which moves with the build's metadata.** PROBLEM: the
  address follows from the whole code, metadata trailer included, and the trailer records file
  paths and remappings that can differ between machines and forge versions with the same
  instructions. SOLUTION: `script/Deploy.s.sol` pins the hash of SeasonArc's instructions without
  the trailer (`SEASON_ARC_INSTRUCTIONS`), before sending and again on the deployed copy.
- **A pin test failed under the shipping settings.** PROBLEM: it assumed the suite's own SeasonArc
  build was never the shipping one, so `forge test` failed it. SOLUTION: the tests check the pin
  against a recorded copy of the shipping build (`test/data/season-arc-runtime.txt`), refuse one
  changed instruction, accept a different trailer, and expect the shipping build accepted under
  the shipping settings and the test profile's build refused.
- **Five boundaries had no test of their own.** PROBLEM: a first slot exactly 30 days ahead, the
  reseed cap on its own, `stalledEpoch`, a feed answering for another round and a second prize
  claim were each untested directly, so breaking the rule passed the suite. SOLUTION: a test for
  each, each seen to fail with its rule broken. A test shows KNOWN_ISSUES 6's ordinary upgrade.

## 0.3.7

The game contract is unchanged (18,930 runtime bytes); the CRE receiver and workflow changed.

- **Winners waited while a settle could not be sent.** PROBLEM: once a slot passed, the workflow
  was told to settle first, and while it could not name a round (the feed not yet published, or
  the slot beyond its search) it sent nothing, so earlier winners went uncredited until someone
  settled by hand. SOLUTION: the receiver's `creditDue()` says whether a credit is due, and the
  workflow sends a credit report meanwhile (one more chain read, 11 at most on that path).
- **A settle short of gas could be logged as a refusal.** PROBLEM: the receiver caught every
  failure of `settleDraw`, so one with no reason (out of gas, say) could credit instead and be
  logged as `SettleRefused`. SOLUTION: a failure with no reason stands, as the game's own
  refusals all carry an error.

## 0.3.6

The contract is 18,930 runtime bytes (18,726 before).

- **An old aggregator still publishing let the settler choose the price.** PROBLEM: a Chainlink
  proxy answers for every aggregator it has had, so while a retired one kept publishing, every
  slot had a provably first round in each phase, and whoever settled chose between two prices,
  whenever the upgrade happened. SOLUTION: an older phase's round counts only if published before
  the next phase's first round (one more feed read per settle, about 10,000 gas); what remains
  needs an upgrade around a slot (KNOWN_ISSUES 6).
- **The deploy could link a SeasonArc no explorer could verify.** PROBLEM: solc's output for the
  library depends on what else is compiled, and after `forge build` or `forge test` the deploy
  script could reuse a 1,464-byte build at another address in place of the 1,310-byte one the source
  reproduces. SOLUTION: `script/Deploy.s.sol` refuses, before sending anything, unless SeasonArc
  lands at the clean build's address; OPERATIONS deploys after `forge clean`.
- **The CRE keeper credited nobody while a draw could not settle.** PROBLEM: `nextAction` puts
  settling first, so for up to 14 days every report was a refused settle. SOLUTION: a refused
  settle report credits earlier winners instead, logging `SettleRefused`.
- **The mutation check could not run, and could miss a failing test.** PROBLEM: `tools/mutate.py`
  did not copy `cre/`, which the tests import, and relied on `--fail-fast`, which on forge 1.8.1
  was seen to report success with a test failing; three workers ran out of memory, and its
  30-minute limit was shorter than one mutant needed. SOLUTION: it copies `cre/`, builds each
  mutant with `--force`, reads the verdict from the test results, runs one worker by default and
  allows an hour per run. Tests added for the receiver's
  workflow pins, a settle due at the slot, tickets at the prediction ceiling, and a rerun after
  the sales stop.
- **The fast season accepted a start the game then refused.** PROBLEM: `START_IN_HOURS=2` is the
  game's own minimum on the fast clock, which a transaction mined a block later misses. SOLUTION:
  the minimum is 3.

## 0.3.5

The contract is unchanged (18,726 runtime bytes); `cre/` was added.

- **A CRE workflow could not reach the game.** PROBLEM: Chainlink's CRE sends signed reports to a
  receiver contract and not calls to a function, and BullsTF has no receiver, so Chainlink's
  replacement for Automation could not run a season. SOLUTION: `cre/contracts/BullsKeeperReceiver.sol`
  accepts reports only from the forwarder and makes the game's three open calls (settle, carry
  on, credit winners and refunds in ticket order); `cre/workflow` is a cron workflow that reads
  what is due, finds the feed round and sends one report a run; `test/Receiver.t.sol` runs a
  whole 30-draw season on reports alone, and `test/Forwarder.t.sol` runs a draw behind
  Chainlink's own forwarder contract (ten of its files vendored under `test/vendor/`).
- **No way to run a whole season in hours.** PROBLEM: the shipped clock is 72 hours a draw, and
  the demo's $10 ticket and 50-ticket minimum cannot be funded from Circle's test USDC (20 per
  address every two hours). SOLUTION: `cre/script/FastSeason.s.sol` deploys the game on a clock 24
  times faster with a 1-token ticket, a 34-ticket minimum and a mintable test token;
  `test/FastSeason.t.sol` runs it to the end on the three-hour clock.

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

- 0.5.0: README, OPERATIONS, GAS, SECURITY, VARIANTS, `cre/README.md` and KNOWN_ISSUES (9, 11, 12,
  14, 16, 18, 20, 21, 23, 24, 26 and 27) follow sealed picks and the other changes, and ECONOMICS.md
  is regenerated; the demo note in `script/BullsSettings.sol` had kept figures from an older model
  ($8.75 at 71 tickets) and now gives the current one. Notices corrected where they still described
  removed features or one case of two: the last draw's short tiers in `_filled`, `totalTicketsSold`
  and `sweepPool`; paid tickets in `lastFieldSize`; free tickets in `ticketCount` and `epochInfo`;
  the zero-step rule in `freeTicketsFor`; which tickets `reveal` skips; the ticket-price bound's
  reason; "live" and "dead" tickets. The keeper script's figures follow GAS.md; GAS.md measures buys
  with a lock of a real lock's size; VARIANTS.md says which settings the deploy script covers. Then:
  `maxPerWallet` counts paid tickets; reveal, not the buy, refuses a prediction over the ceiling;
  `WalkProgress` is not emitted by scan calls; a secret must be fresh for every ticket and a client
  sends a free seal whenever its wallet may qualify; `BadSetting` and the receiver's round-0 cases
  described; README's status carries the version tested on Base Sepolia; KNOWN_ISSUES 9 gives the
  lock's clock limit and the fresh-secret rule, 18 the scan's one stuck case, 26 the prizes returned
  (about $71,000, not $80,000). Then: what the beneficiary gets from the last draw's sweep; when
  `claimSweep` refuses; the zero-seal buy described once in the header; the opening-wait bound's
  remainder; SECURITY lists the round-id cast and says 0.5.0 has not yet run on Base Sepolia.
  ECONOMICS.md shows how many tickets win and who gains by the share of loyal wallets
  (`sim/economics.py`), and README says winners number a tenth of the paid tickets rather than of
  all tickets. Then: SEPOLIA_TESTS.md adds seasons 17 and 18, run on 0.5.0 (sealed picks, a last draw
  swept over every paid ticket, a quarter of the paid tickets winning, a stalled game closed);
  README and SECURITY say 0.5.0 has run on Base Sepolia; the mutation result covers all 127 mutants
  on the final code. Then: seasons 19 (every draw settled by the CRE workflow from Chainlink's
  simulator) and 20 (BullsBTCtf on Arbitrum Sepolia) are added to SEPOLIA_TESTS.md, and the fork
  test places SeasonArc before building the game, which refuses a chain without it; the fork suite
  passes on all three chains for 0.5.0. Then, after a review of the pushed repo: two NatSpec
  lines and the settle script's comment give the quarter winner cap and the measured settlement
  calls; the large-field test seats its buyers one call at a time (it predated sealed picks) and
  settles 250,000 and 500,000 tickets on 0.5.0; the random campaign buys with a zero seal too;
  KNOWN_ISSUES 2 and 23, cre/README, SECURITY and SEPOLIA_TESTS drop stale lines; the opener and
  SeasonArcCopy.sol are named MIT in LICENSE; OPERATIONS adds the measured keeper rates and the
  tickets a draw each pace can take, with KNOWN_ISSUES 29 on it; the play page says no season is
  running.
- 0.4.2: the gas-limit tests are held on the shipping settings only, so the test-settings job
  passes; the worst credit report is held to the workflow's 6 million; SECURITY.md's suite table
  adds Variants and counts the gas tests; the mutation check covers the keeper's crediting rules
  as well; a "3.6 million" corrected to 3.7 million; `claimFreeTickets` says two entries may
  name the same prediction. SEPOLIA_TESTS.md adds season 16 (a choppy crowd) and records that
  season 11 was settled and credited by the CRE workflow in Chainlink's simulator; README,
  `cre/README.md` and KNOWN_ISSUES 23 say the same.
- 0.4.0: ECONOMICS.md (generated) covers free tickets and late money at the 50% opening, with no
  late-entry price; README, OPERATIONS, SECURITY, VARIANTS, KNOWN_ISSUES (4, 9 to 12, 21, and 24
  to 27 new) and the Season Lab follow the new settings; SEPOLIA_TESTS.md says late money for
  what it called whales and adds season 10 and its check run, both deployed from 0.4.0.
- 0.3.16: SEPOLIA_TESTS.md adds seasons 5 to 9: a control beside test builds of free tickets for
  wallets that keep playing, pick-later, a usual-buy cap and winner places on paid tickets, with
  results by player group and a sudden drop in players.
- 0.3.15: SEPOLIA_TESTS.md notes SeasonArc's Basescan verification.
- 0.3.14: SEPOLIA_TESTS.md added (the Base Sepolia season, a receiver-driven draw and a stall close,
  and the mainnet deploy rehearsal, with transactions); README and SECURITY status updated;
  SeasonArc's folder refreshed from upstream commit `2b37e72` (documents and tests only;
  `src/SeasonArc.sol` is unchanged, so the build and its address are too); VARIANTS no longer names
  Base for the stock variants, whose feed and chain are not yet chosen; OPERATIONS: the keeper
  script runs with `--evm-version cancun`, and `--slow` for a smart-account signer; cre/README
  likewise.
- 0.3.13: OPERATIONS gains "Choosing a field cap" (settling and crediting times, the 70 to 80% rule,
  the model's figures); GAS.md gains the large-field rows; README, SECURITY and VARIANTS updated.
- 0.3.12: VARIANTS.md added; README, OPERATIONS and SECURITY updated for it. A GitHub workflow runs
  both suites, the model checks, the comment lint and the CRE workflow's tests on every push to main.
- 0.3.11: `cre/README.md` lists two things for the first simulator runs to confirm (the wording
  of a refused trial, and whether a reply includes the receiver's outcome); README's workflow test
  count corrected.
- 0.3.10: the receiver's NatSpec and `cre/README.md` cite Chainlink's suggestion to put the
  scheduled time in each report and say why it is left out, and say that the forwarder's
  signatures do not cover the receiver a report goes to; `cre/README.md` says reads use the
  latest block and why, and that the staging config needs the receiver's address before the
  simulator will start; KNOWN_ISSUES 23 and SECURITY describe the trial settle.
- 0.3.9: the play page and the Season Lab are under the Business Source License with the game
  (LICENSE, README, their own headers); OPERATIONS gives SeasonArc's address and code hash as what
  a build of this repository gives, says what a deploy refusal means, and to run `forge clean`
  after a `foundry.toml` change; it points to SeasonArc's README for the instructions hash of each
  release.
- 0.3.8: OPERATIONS and GAS.md describe the instruction pin and say a full build can give another
  SeasonArc copy, as measured, not that it does; "Checking a deployment" gives the instruction
  hash, with the address and whole-code hash as our builds' values; KNOWN_ISSUES 6 adds the
  ordinary upgrade (the price can depend on when the draw is settled); OPERATIONS says to use
  `--force` on forge 1.8.1 after editing `src/`, what a refusal after `forge clean` means, and
  that a workflow's ID changes with its code or config; the CRE workflow files carry an SPDX
  licence line. Two pages added: `play/index.html` (a practice season against a simulated crowd
  and price, and wallet play on Base Sepolia with a leaderboard and the crowd's middle prediction
  after each draw) and `sim/season-lab/index.html` (the settings as dials, a season's prizes by
  draw). Both run an exact port of `sim/bulls.py`, checked against it to the unit.
- 0.3.7: the CRE docs make pinning the deployed workflow's ID a required step before it runs
  unattended (receiver NatSpec, `cre/README.md`, OPERATIONS); note that a failed report sent again
  later only repeats an open call; KNOWN_ISSUES 23 states when crediting carries on and that a
  refused draw with nothing to credit fails every run until the workflow is paused; the CRE
  quotas (10 million gas, 15 reads) link to Chainlink's Service Quotas page; overlapping runs noted.
- 0.3.6: KNOWN_ISSUES 6 rewritten for the overlap rule, 16 (a rerun filled before the sales stop
  still runs) and 23 (the refused-settle credit, the search staying in the current phase);
  README's fuzz claim states the runs made; OPERATIONS deploys from a clean build and lists
  SeasonArc's address and code hash; GAS.md explains 1,310 against 1,464; the contract's notices
  describe the overlap rule.
- 0.3.5: README, OPERATIONS, SECURITY and KNOWN_ISSUES 23 describe `cre/`; the keeper script's
  notice points to it; the licence lists `cre/` as MIT. OPERATIONS adds "Keys" (a hardware wallet
  to deploy, ownership of the game and receiver moved to a multisig before a live season) and
  SECURITY what a stolen owner key reaches.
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
