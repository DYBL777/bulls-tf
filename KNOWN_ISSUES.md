# Known issues

What is known to be weak, unverified or carried as a risk in BullsTF, and what each costs. A report
about anything here is still welcome: this list records what is known, not what is acceptable.

## Verification

**1. No outside review.** Nobody outside has audited the contract. Everything in SECURITY.md is the
project's own testing, however thorough, and it cannot stand in for an independent audit.

**2. The fork suite has not been run.** `test/fork/Fork.t.sol` checks the shipped
feed, sequencer and USDC addresses against Base, Arbitrum One and Base Sepolia and runs the pinned
read on real round ids. It needs RPC access and has not been run, so the addresses are checked
against Chainlink's documentation and the block explorer but not yet against the chains themselves.

**3. No season has run against a live feed.** Every settlement in the suite reads a mock feed that
follows a Chainlink proxy's round-id packing.

## Oracle and chain

**4. Settlement depends on Chainlink.** A draw settles only on the first round its feed publishes at
or after the slot, and, where the deployment has a sequencer feed, only while the sequencer has been
up for an hour. If the feed or the sequencer stops, the draw waits. If neither recovers, or a feed
upgrade leaves no acceptable round (6), or the first round after the slot is at the feed's bounds
(7), the game may be closed 14 days after the draw's slot: the draw's tickets are refunded and the
pot is shared per ticket among the draws that ran, whatever each ticket paid: a ticket bought at the
late price takes the same share as one at the ticket price.

**5. The settled price is the first update at or after the slot, not the price at the slot.** A
Chainlink feed publishes on a heartbeat or when the price moves past a deviation threshold, so the
first round after a slot can come some minutes later. Each feed's current heartbeat and threshold
are on Chainlink's [price feed addresses page](https://docs.chain.link/data-feeds/price-feeds/addresses)
(choose Base, Arbitrum One or Base Sepolia); Chainlink changes them from time to time, so they are
not restated here. Every player faces the same rule, and outside a feed upgrade around the slot (6)
the round is fixed by the slot, not chosen by whoever settles.

**6. Around a feed upgrade, the settled round may not be unique, or may not exist.** A Chainlink
proxy packs a phase number into its round ids and keeps answering for every aggregator it has had,
and an old aggregator may go on publishing after the switch. The contract proves a round is the
first after the slot by reading the round before it, and accepts an older phase's round only if it
was published before the next phase's first round; so two aggregators publishing at once offer one
round per slot, not one each. For the first round of a phase the lookup of the round before
fails, and the contract accepts it only if it was published within an hour of the slot. That
leaves four cases, all in `test/Boundaries.t.sol`, each needing a feed upgrade around a slot:

- The ordinary upgrade, where the new aggregator runs beside the old one before the proxy
  switches, with the switch between a slot and its settlement: settled before the switch, the
  draw takes the old aggregator's round; settled after it, that round was published after the
  new phase began and is refused, and the draw takes the new aggregator's round. One round is
  acceptable at any moment, but which one depends on when the draw is settled. With a keeper, the
  gap between a slot and its settlement is minutes.
- The new aggregator's first round lands within an hour after the slot and the old one published
  in between: both rounds are accepted, and whoever settles chooses between two prices.
- The old aggregator's last round is before the slot and the new phase's first round comes more
  than an hour after it: no round is accepted.
- The old aggregator is silent across the slot for over an hour, the new phase's first round comes
  more than an hour after the slot, and the old one's next round comes after that: the old round
  is superseded and the new one is outside the hour, so no round is accepted.

A draw no round settles waits for the stall close, 14 days after its slot, which ends the season.
Proving firstness across the boundary by finding the previous phase's last round would close these;
that takes a search the contract does not make. BullsEthCRE, which this rule comes from, accepts
every phase's rounds, so there an old aggregator still publishing offers a second round at every
slot, whenever the upgrade happened.

**7. The answer bounds come from the aggregator behind the proxy, and may not bind.** The contract
refuses an answer at or beyond the `minAnswer` or `maxAnswer` of the aggregator the feed's proxy
points at, read through the proxy's `aggregator()`. BullsEthCRE reads them from the proxy itself,
which does not expose them, so there the check is skipped. This is one of three changes to its
pinned read; the others are that a round's `answeredInRound`, which Chainlink marks deprecated, is
not read, and the overlap rule of KNOWN_ISSUES 6. The bounds are read by low-level call: a bound that cannot be read, or comes back malformed,
is skipped, and a `maxAnswer` of zero or below means no ceiling.
Three consequences:

- Newer Chainlink aggregators may set the bounds very wide or not expose them. There the check is
  live but may never refuse an answer. The fork suite logs the real figures for each shipped feed.
- The bounds are those of the proxy's current aggregator. Across a feed upgrade (6), a round from
  the previous aggregator is checked against the new one's bounds.
- If the first round at or after a slot is at a bound, it is refused, and every later round of the
  same phase is refused as not the first. A draw holding at least `MIN_FIELD` tickets then cannot
  settle (unless a feed upgrade near the slot offers a new phase's round within the hour, 6), and 14
  days after its slot anyone may close the game, which ends the season (4). Without the check, the
  draw would settle on the price the bound held the feed to. `test/Pinned.t.sol` shows the case end
  to end.

**8. USDC can be frozen.** Circle can freeze an address. A frozen winner cannot withdraw (its credit
stays on the books), a frozen beneficiary cannot take the residue, and a frozen contract would hold
everything. If USDC is taken from the contract, the residue claim pays the beneficiary only what is
left once players, the treasury and any sweep are covered, which may be nothing; the unpaid part of
the beneficiary's share stays on the books, and `solvency()` reports the gap.

## Game design

**9. Predictions are public.** Every prediction is visible on-chain from the moment it is bought, so
a later buyer can see where the crowd sits. The buy-order rule takes the edge off copying an exact
number (the copy ranks behind the original), but a neighbouring number is open to anyone. Picks
close 24 hours before the slot, so nobody buys with the last day's price in hand. Whoever sends the
transaction that resolves a draw can buy the first ticket of the next draw in the same transaction,
and the first ticket on a number ranks first on an exact tie. On Base and Arbitrum One the
sequencer orders transactions, so it decides which of two buys of the same number lands first.

**10. The ticket limit per wallet is per address.** Anyone can make more addresses. The limit (one
on the shipped games, five on the demo) shapes ordinary play; it does not stop someone who wants
many tickets.

**11. The late-entry price holds against a steady crowd, not a shrinking one.** The late price is a
fixed 2.25x the ticket. What a late ticket is worth is the draw's prize money over its field, and
the pot behind it was built by the crowd that played earlier. If the crowd shrinks late in the
season, every late ticket is worth more, and a fresh wallet buying only the last draw comes out
ahead at average skill. A raid of 1% of the field on draw 30 nets -11.5% against a steady 10,000,
-0.9% if the crowd falls 15% from draw 21, +3.7% if it falls 20%, +10.4% if it loses 2% a draw from
draw 16, and +52.4% if it falls 50% (ECONOMICS.md, "When the crowd shrinks"). What a raid wins comes
out of the same draw's prizes, so it is taken from the wallets that stayed; the books are
unaffected. The same shrinking crowd raises what the loyal wallets' late tickets are worth too, at
the ticket price they pay.

A related effect holds even with a steady crowd: early tickets carry less prize money than late ones
(about $2.52 a ticket on draw 1 against $19.92 on draw 30 at 10,000 wallets), so a whole season nets
-20% at average skill, the treasury's share, while a wallet that starts at draw 10 nets about -0.1%,
because by draw 21 it has played enough draws to pay the ticket price.

BullsTF keeps the fixed late price and pays the whole pot on the last draw. Two alternatives, not
made here: a late price that follows the pot, so that from draw 21 a wallet short of the threshold
pays the larger of 2.25x and what an average ticket in that draw is expected to win, which closes
the raid whatever the crowd does; or Lettery TF's per-ticket rebate, which keeps part of the pot
back from the last draw and returns it to every ticket of the season, so the last draw pays less and
a whole season is rewarded rather than the end of one.

**12. Prizes clearing the ticket price is a target, not a guarantee, and small fields miss it.**
Nothing in the contract checks a prize against the ticket price; the settings are tuned to aim at
it. In a field that does not divide evenly, rounding the winner counts up adds winners, and in a
small field that dilutes the tier-three prize: of the field sizes from 100 to 3,000, 50 put draw
one's tier-three prize under $10, all at 422 tickets or fewer, the lowest $9.32 at 121 tickets
(ECONOMICS.md, "Small fields and rounding"). In the larger crowds modelled, every tier-three prize
clears the ticket.

The same rounding makes a tier's prize per winner move less smoothly than the prize per ticket.
When a small field shrinks without a tier losing a winner, that tier's pool is shared as many
ways as before, so each prize in it falls even though the prize per ticket rose: from 150 tickets
to 101, tier one keeps two winners and each tier-one prize falls by more than a quarter. A field
that grows past a whole hundred gains a tier-one winner the same way (from 100 to 101, each
tier-one prize roughly halves). In our runs of 30-draw seasons where players only left, this
showed in small fields, the worst single dip about 44% with fields down to 100, and none with
fields kept at 1,000 or more (`test/Opening.t.sol`).

**13. Equal-distance predictions either side of the price rank the lower one first.** When the price
falls exactly half way between two steps, a prediction one step below and one step above are equally
close. The lower one ranks first, even if it was bought later. At one-cent steps this needs the
feed's answer to land on an exact half cent. Ranking the two by buying order instead would need the
walk to interleave two buckets' tickets by ticket id.

**14. The walk's cost depends on the crowd.** Settlement work follows the number of distinct
predictions inside the winning band and the empty price range crossed. A crowd spread thin takes
more calls than one bunched near the price: at the field cap, from 3 calls for a crowd spread around
the price with a standard deviation of $50 to 19 when every ticket sits on its own cent. The
heaviest single call measured is under 7 million gas (GAS.md). Each call is bounded and makes
progress, so a settlement finishes if someone keeps calling.

**15. The prediction ceiling.** Predictions above $1,000,000 for ETH or $100,000,000 for BTC are
refused. The ceiling bounds the walk. If the price itself passed the ceiling, every prediction would
sit below it and the game would still settle.

## Operations

**16. Cancelled draws do not move the clocks.** A draw under `MIN_FIELD` tickets is refunded and
reruns, but the stall clock and the 7-day sales stop both count from the last draw that completed.
After a completed draw, two prompt cancellations in a row, or one cancelled more than a day late,
reach the sales stop. Past it nothing is sold until a draw completes: a rerun that already holds
`MIN_FIELD` tickets still settles at its slot and sales reopen (`test/Stall.t.sol`), and one that
does not runs out to a stall close. An under-subscribed season ends that way. A draw before the last that SeasonArc sizes to nothing is cancelled the same way; with at
least `MIN_FIELD` tickets' money in the pot that is not expected, and `test/Season.t.sol` forces it
to show the refund.

**17. A late settlement can push the next draw.** The next draw opens on the first slot of the
schedule that leaves a full 24-hour buying window, so a settlement more than a day late skips a
slot. The schedule stays on its grid, but the season takes longer.

**18. Somebody has to settle, and winners or a keeper have to claim.** Nothing settles on its own.
Settling, carrying a settlement on and crediting tickets are open to anyone, and
`script/Settle.s.sol` does all three, but a winner whose ticket nobody credits has to credit it and
then withdraw: two transactions. While a settlement is under way across several calls, the game
cannot be stall-closed and sells no tickets until someone finishes it with `continueSettle`; each
call makes progress and reads no feed. Credited prizes and refunds have no deadline: they stay
claimable for as long as the contract exists. After a stall close, a sweep share nobody claims stays
in the contract: no call sends it on.

**19. A mistake at deploy is permanent.** Every setting, both feeds and the beneficiary are fixed at
deploy, and no call changes them. The constructor refuses settings outside its bounds, and a token,
feed, sequencer feed or SeasonArc link with no code at its address. The deploy script checks the
feed's description and decimals, the sequencer's answer and SeasonArc's instructions before
deploying, and the SeasonArc link and instructions after. Anyone can check a deployment against this repository (OPERATIONS.md, "Checking a
deployment").

**20. Rounding goes to the beneficiary.** Per-winner prizes are rounded down, what is left stays in
the pot, and what is in the pot when the last draw resolves goes to the beneficiary. In every
modelled season that is under a cent.

**21. The demo settings trade the $10 target for a running game.** The Base Sepolia demo runs a draw
with 50 tickets rather than 100 and lets a wallet hold five tickets in a draw, so that a small group
of testers keeps draws running. At its smaller fields, rounding the winner counts up puts draw one's
tier-three prize under the ticket more often: 67 field sizes from 50 to 422, the lowest $8.75 at 71
tickets (ECONOMICS.md, "Demo settings"). A five-ticket wallet covers more of the price range than a
one-ticket wallet. The demo has no sequencer check, because Chainlink lists no sequencer feed for
Base Sepolia.

**22. Base's ETH/USD feed may be listed with more than one proxy.** BullsETHtf reads the standard
`eth-usd` proxy (address in `script/BullsSettings.sol`). When this was written, Chainlink's price
feed addresses page for Base also listed a Shared SVR proxy for ETH/USD, as the primary address.
Check that page before deploying. The fork suite checks the standard proxy's description and
decimals.

**23. The optional CRE keeper has limits.** `cre/` makes the settle, carry-on and credit calls from a
Chainlink CRE workflow, through a receiver contract. It sends one report a run, and a credit report
looks at 100 tickets, so a field near the 111,111 cap needs about 1,100 credit reports a draw: use
a shorter schedule or send batches with `script/Settle.s.sol`. Its round search reaches a round 31
back from the feed's latest, within the feed's current phase; a slot further back, or before a
feed upgrade, is settled with the keeper script. Each run tries the settle as a read before
sending it, so a draw the game will not settle (KNOWN_ISSUES 6 and 7) is tried again every run
until the stall close without a failed transaction each time. Only a trial failure that says the
call reverted counts as a refusal; any other failure (out of gas, since CRE documents no gas limit
for reads; a node error; unfamiliar wording) sends the settle, so a surprise costs a failed
transaction rather than a waiting draw. How CRE words a refused trial is not yet confirmed: it is
one of the checks for the first simulator run (`cre/README.md`).
A settle refused on chain after an accepted trial (the state changed in between) credits earlier
winners instead, while any are due, and otherwise fails. While the workflow cannot name a round or
the game refuses the trial, it credits earlier winners instead when any are due, and otherwise
sends nothing. The receiver and the workflow are tested against mocks, and
the receiver behind Chainlink's forwarder contract with test signers (`test/Forwarder.t.sol`); they
have not been run in the CRE simulator or on a CRE network, which forwarder version a network runs
has not been checked, and deploying a workflow needs Chainlink's approval. The game does not depend
on any of this: if the workflow stops, anyone makes the same calls (`cre/README.md`).
