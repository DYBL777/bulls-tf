# Known issues

What is known to be weak, unverified or carried as a risk in BullsTF, and what each costs. A report
about anything here is still welcome: this list records what is known, not what is acceptable.

## Verification

**1. No outside review.** Nobody outside has audited the contract. Everything in SECURITY.md is the
project's own testing, however thorough, and it cannot stand in for an independent audit.

**2. The fork suite needs RPC access, so it is run by hand.** `test/fork/Fork.t.sol` checks the
shipped feed, sequencer and USDC addresses against Base, Arbitrum One and Base Sepolia, runs the
deploy script's checks and deployment there and the pinned read on real round ids. It passed on all
three chains for 0.5.0 (14 December 2026, through public RPC nodes). The GitHub run skips it, so a
change to the addresses or to those chains shows only when it is run again.

**3. Seasons have run only against a test network's feed.** Every settlement in the suite reads a
mock feed that follows a Chainlink proxy's round-id packing. The Base Sepolia seasons settled on
Chainlink's live ETH/USD feed there (SEPOLIA_TESTS.md); no season has run on Base or Arbitrum One.

## Oracle and chain

**4. Settlement depends on Chainlink.** A draw settles only on the first round its feed publishes at
or after the slot, and, where the deployment has a sequencer feed, only while the sequencer has been
up for an hour. If the feed or the sequencer stops, the draw waits. If neither recovers, or a feed
upgrade leaves no acceptable round (6), or the first round after the slot is at the feed's bounds
(7), the game may be closed 14 days after the draw's slot: the draw's tickets are refunded and the
pot is shared per paid ticket among the draws that ran; free tickets take no share.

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
not read, and the overlap rule of KNOWN_ISSUES 6. The bounds are read by low-level call: a bound
that cannot be read, or comes back malformed, is skipped, and a `maxAnswer` of zero or below means
no ceiling. Three consequences:

- Newer Chainlink aggregators may set the bounds very wide or not expose them. There the check is
  live but may never refuse an answer. The fork suite logs the real figures for each shipped feed:
  on 27 November 2026 all three reported a minimum of 1 and a maximum near 9.6e52, so on those
  feeds the check does not bind.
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

**9. Sealed picks hide the field only as well as the lock.** A buy posts a hash of (buyer,
prediction, secret) and, in `locked`, the prediction and secret encrypted to a drand round, so a
sealed pick cannot be read from the chain while picks are open. The contract does not read or check
`locked`. A client that locks to a round before picks close shows its own pick early; a lock that
does not open to the sealed pick leaves the ticket for its buyer alone to open, and a ticket nobody
opens cannot win. A buyer who holds the secret can open its own ticket at any time until settlement
starts, which can be up to an hour after the slot (26), so it may wait to see the price before
deciding. Opening or not changes whether its own ticket can win and, in a draw where few tickets are
opened, how many winner places are filled (26); a ticket left sealed drops out of the ranking, so
the tickets behind it each move up a place, and one may move up a tier. A buy with a zero seal
(reusing the wallet's last opened pick) is in the open from the moment it is bought. The seal holds
no draw or ticket and the predictions are few, so every ticket needs a fresh random secret: one
reused with the same prediction, or one that can be guessed, gives the pick away (`lock.mjs` draws
32 random bytes each time). The lock opens on drand's clock, which keeps real time, while buys close
on the chain's: `lock.mjs` locks to the first round 60 seconds (its margin, which it takes as an
argument) after picks close, so if the chain's clock trails real time by more than that, as it can
while a sequencer catches up after a stall, the key is out while buys still land and a buyer could
read every lock first. Example: picks close at 12:40 and the sequencer stalls from 12:35 to 12:45;
the key is out at about 12:41, and blocks made after 12:45 are stamped from 12:35 on, so a buy made
with the field in hand can land stamped before 12:40. A wider margin covers a longer lag and leaves
the keeper less time to open. Picks close 24 hours before the slot, so nobody buys with the last
day's price in hand. Whoever sends the transaction that resolves a draw can buy the first ticket of
the next draw in the same transaction, and between two tickets on the same number the earlier one
ranks first; on Base and Arbitrum One the sequencer orders transactions, so it decides which of two
buys lands first.

**10. The ticket limit per wallet is per address, and so is the free-ticket gate.** Anyone can make
more addresses. The limit (one on the shipped games, five on the demo) shapes ordinary play; it does
not stop someone who wants many tickets. The free-ticket gate counts draws played per address too,
so ten addresses that each buy one ticket every draw each earn a free ticket a draw from draw 12.
That is the play the gate rewards, done ten times over: each address pays for every draw it plays.
In the Base Sepolia seasons a scripted small-wallet farm of this kind got back $1.54 and $1.13 per
$1 (SEPOLIA_TESTS.md, seasons 8 and 9).

**11. Free tickets hold against a steady crowd, not a deep fall.** Late money (wallets that skip the
early draws and buy only the rich late ones) is answered by free tickets for wallets that keep
playing: from 11 draws played, each paid ticket a wallet buys brings a free one, up to its usual buy,
so a late wallet meets two tickets from every loyal wallet for its one at average skill. What a late
ticket is worth is the draw's prize money over every ticket in it, and the pot behind it was built
by the crowd that played earlier. If the crowd shrinks late in the season, every late ticket is
worth more. A raid of 1% of the field on draw 30 nets -18.1% against a steady 10,000 holding its
free tickets, -9.8% if the crowd falls 15% from draw 21, -6.3% if it falls 20%, -0.9% if it loses 2%
a draw from draw 16, +2.4% if it falls 30% and +31.6% if it falls 50% (ECONOMICS.md, "When the crowd
shrinks"). With no free tickets the same raids net +62.9% to +161.8%. What a raid wins comes out of
the same draw's prizes, so it is taken from the wallets that stayed; the books are unaffected.

The figures assume every wallet that qualifies keeps buying, so it gets its free ticket. A crowd
that plays only some draws qualifies later or never, and the raid does better against it. A whole
season at average skill nets -20%, the treasury's share; starting at draws 2 to 9 nets a little
better, and buying only the closing draw nets -18.1% (ECONOMICS.md, "Free tickets for wallets that
keep playing"). There is no late-entry price; the setting was removed in 0.5.0. For comparison,
measured on 0.4.x, a 2.25x late price from draw 21 at a 35% opening, with no free tickets, held the
same 1% raid on draw 30 to a loss in two of these six crowds (-11.5% steady, -0.9% at a 15% fall),
where free tickets at 50% hold it to a loss in four.

**12. Prizes clearing the ticket price is a target, not a guarantee, and small fields miss it.**
Nothing in the contract checks a prize against the ticket price; the settings are tuned to aim at
it. Winner counts are whole numbers (each tier's share rounded down, with at least one winner a
tier), so in a small field a tier can be shared more ways than its share of the field, which
dilutes its prize: at the shipped 50% opening, the lowest draw-one tier-three prize from 100 to
3,000 tickets is $13.20, at 120 tickets, and at a 35% opening 62 of those field sizes would put it
under $10 (ECONOMICS.md, "Small fields and rounding"). In every crowd modelled, every tier-three
prize clears the ticket.

The same rounding makes a tier's prize per winner move less smoothly than the prize per ticket.
When a small field shrinks without a tier losing a winner, that tier's pool is shared as many
ways as before, so each prize in it falls even though the prize per ticket rose: from 299 tickets
to 200, tier one keeps two winners and each tier-one prize falls by more than a quarter. A field
that grows to a whole hundred gains a tier-one winner the same way (from 199 to 200, each tier-one
prize roughly halves; `test/Opening.t.sol`). In a run of the Python model over 300 random 30-draw
seasons where players only left, the worst single dip was about 37% with fields down to 100, and
about 1% with fields kept at 1,000 or more.

**13. Equal-distance predictions either side of the price rank the lower one first.** When the price
falls exactly half way between two steps, a prediction one step below and one step above are equally
close. The lower one ranks first, even if it was bought later. At one-cent steps this needs the
feed's answer to land on an exact half cent. Ranking the two by buying order instead would need the
walk to interleave two buckets' tickets by ticket id.

**14. The walk's cost depends on the crowd.** Settlement work follows the number of distinct
predictions inside the winning band and the empty price range crossed, and a scan of the draw's
tickets (below): at the field cap a settlement took 40 to 49 calls in the crowds measured. The
heaviest single call measured is under 7 million gas (GAS.md). Each call is bounded and makes
progress, so a settlement finishes if someone keeps calling. Only opened tickets are walked. Once
the lines are placed, a scan reads the draw's ticket ids from the first, eight at a time for four
work units, to find each line's last winner inside its bucket, so every draw also costs about one
unit for every two tickets up to the last line's winner, whatever the crowd's shape: a field of
10,000 spread around the price took 6 calls, against 2 before picks were sealed. At the contract's
ceiling of 1,111,110 tickets that is about 365 calls (500,000 took 179), about 18 hours at one
call every 3 minutes, inside the 24 hours a draw has to settle before the next one moves
(OPERATIONS, "Choosing a field cap").

**15. The prediction ceiling.** Predictions above $1,000,000 for ETH or $100,000,000 for BTC are
refused. The ceiling bounds the walk. If the price itself passed the ceiling, every prediction would
sit below it and the game would still settle.

## Operations

**16. Cancelled draws do not move the clocks.** A draw under `MIN_FIELD` tickets is refunded and
reruns, but the stall clock and the 7-day sales stop both count from the last draw that completed.
After a completed draw, two prompt cancellations in a row, or one cancelled more than a day late,
reach the sales stop. Past it nothing is sold until a draw completes: a rerun that already holds
`MIN_FIELD` tickets still settles at its slot and sales reopen (`test/Stall.t.sol`), and one that
does not runs out to a stall close. An under-subscribed season ends that way. A draw in which
nobody opened a ticket is cancelled the same way (26). A draw before the last that SeasonArc sizes
to nothing is cancelled too; with at least `MIN_FIELD` tickets' money in the pot that is not
expected, and `test/Season.t.sol` forces it to show the refund.

**17. A late settlement can push the next draw.** The next draw opens on the first slot of the
schedule that leaves a full 24-hour buying window, so a settlement more than a day late skips a
slot. The schedule stays on its grid, but the season takes longer.

**18. Somebody has to open the picks and settle, and winners or a keeper have to claim.** Nothing
opens or settles on its own. Opening sealed picks once picks close, settling, carrying a settlement
on and crediting tickets are open to anyone, and `script/Settle.s.sol` settles, carries on and
credits; opening the picks needs the drand key for the round they were locked to, which
`script/opener/open.mjs` fetches to decrypt each ticket's lock (23). A winner whose ticket nobody
credits has to credit it and then withdraw: two transactions. While a settlement is under way across
several calls, the game cannot be stall-closed and sells no tickets until someone finishes it with
`continueSettle`; each call makes progress and reads no feed. If the ticket scan ever reverted
`ScanIncomplete`, every later `continueSettle` would too and the stall close would stay refused, so
the money would stay in the contract; no path to it was found, and the invariant campaigns check the
books it guards. Credited prizes and refunds have no deadline: they stay claimable for as long as
the contract exists. After a stall close, or a closing draw with short tiers, a sweep share nobody
claims stays in the contract: no call sends it on.

**19. A mistake at deploy is permanent.** Every setting, both feeds and the beneficiary are fixed at
deploy, and no call changes them. The constructor refuses settings outside its bounds, and a token,
feed, sequencer feed or SeasonArc link with no code at its address. The deploy script checks the
feed's description and decimals, the sequencer's answer and the recorded SeasonArc's instructions
before deploying, and the SeasonArc link and instructions after. Anyone can check a deployment
against this repository (OPERATIONS.md, "Checking a deployment").

**20. Rounding goes to the beneficiary.** Per-winner prizes are rounded down, what is left stays in
the pot, and what is in the pot when the last draw resolves goes to the beneficiary. A tier of the
last draw left short of winners by unopened tickets is swept over the season's paid tickets (item
26), and what the sweep cannot divide, at most one unit of the token (a millionth of a dollar) per
season ticket in all, goes to the beneficiary too. In every modelled season that is under a cent.

**21. The demo settings thin the prizes for a running game.** The Base Sepolia demo runs a draw
with 50 tickets rather than 100 and lets a wallet hold five tickets in a draw, so that a small group
of testers keeps draws running. At its smaller fields, whole-number winner counts dilute draw
one's tier-three prize further: from 50 to 1,000 tickets the lowest is $12.32, at 70 tickets
(ECONOMICS.md, "Demo settings"). A five-ticket wallet covers more of the price range than a
one-ticket wallet, and once past the gate it may get up to five free tickets a draw, one with each
paid ticket. The demo has no sequencer check, because Chainlink lists no sequencer feed for Base
Sepolia.

**22. Base's ETH/USD feed may be listed with more than one proxy.** BullsETHtf reads the standard
`eth-usd` proxy (address in `script/BullsSettings.sol`). When this was written, Chainlink's price
feed addresses page for Base also listed a Shared SVR proxy for ETH/USD, as the primary address.
Check that page before deploying. The fork suite checks the standard proxy's description and
decimals.

**23. The optional CRE keeper has limits, and does not open sealed picks.** `cre/` makes the settle,
carry-on and credit calls from a Chainlink CRE workflow, through a receiver contract. Neither it nor
`script/Settle.s.sol` opens sealed picks; `script/opener/open.mjs` does, and has to run alongside
either. Without it, a draw waits an hour as shipped (20 minutes on the fast test season) past its
slot and is then cancelled and refunded if no buyer opened a ticket, or runs on the tickets that
were opened, the rest losing (26). It sends one report a run, and a credit report looks at 100
tickets, so a field near the 111,111 cap needs about 1,100 credit reports a draw: use a shorter
schedule or send batches with `script/Settle.s.sol`. A credit report stops looking once it is down
to `SCAN_GAS_FLOOR` (300,000) plus `CREDIT_GAS_EACH` (40,000) for each ticket it has found, credits
what it found and moves the cursor that far. In our tests a report went through at every gas limit
from 300,000 to 6 million, in steps of 100,000. Its round search reaches a round 31 back from the
feed's latest, within the feed's current phase; a slot further back, or before a feed upgrade, is
settled with the keeper script. Each run tries the settle as a read before sending it, so a draw the
game will not settle (KNOWN_ISSUES 6 and 7) is tried again every run until the stall close without a
failed transaction each time. Only a trial failure that says the call reverted counts as a refusal;
any other failure (out of gas, since CRE documents no gas limit for reads; a node error; unfamiliar
wording) sends the settle, so a surprise costs a failed transaction rather than a waiting draw. How
CRE words a refused trial is not yet confirmed: seasons 11 and 19, the workflow's two seasons in the
CRE simulator, had no refused draw (`cre/README.md`). A settle refused on chain after an accepted trial
(the state changed in between) credits earlier winners instead, while any are due, and otherwise
fails. While the workflow cannot name a round or the game refuses the trial, it credits earlier
winners instead when any are due, and otherwise sends nothing. The receiver and the workflow are
tested against mocks, and the receiver behind Chainlink's forwarder contract with test signers
(`test/Forwarder.t.sol`). The workflow has run two seasons in the CRE simulator with real
transactions (seasons 11 and 19 in SEPOLIA_TESTS.md) but not on a CRE network, which forwarder version a
network runs has not been checked, and deploying a workflow needs Chainlink's approval. The game
does not depend on any of this: if the workflow stops, anyone makes the same calls
(`cre/README.md`).

## Free tickets and sealed picks

**24. Free tickets come with the buy, or not at all.** Nothing is claimed later: a paid buy by a
qualified wallet brings its free ticket in the same call, sealed with the buy's `freeSeal` if one is
given, otherwise on the paid ticket's own seal and pick. Each paid buy brings at most one, up to what
`freeTicketsFor` allows (its usual buy, less what it has taken in the draw). A buy that
fills the field's last place brings none, and that free ticket is not owed later (27). Buying a
free ticket costs gas on top of the buy (GAS.md).

**25. The usual buy is fixed at qualifying.** A wallet's free tickets in a draw are capped at its
average tickets a draw over the 11 draws it qualified on, rounded down. A buy brings at most one, so
it never holds more free tickets in a draw than paid ones. A wallet that qualified buying one ticket
a draw keeps a usual buy of one however many it buys later, so a wallet cannot qualify cheaply and
then take many free tickets in the rich draws; a wallet that buys more as it comes to like the game
is not rewarded for it either. At the shipped one ticket a wallet, every qualified wallet's usual
buy is one.

**26. A ticket nobody opens stays in the field and cannot win.** Winner counts and the draw's size
come from the paid field, sealed tickets included. Settlement waits until every ticket is open or
`REVEAL_GRACE` (an hour as shipped, 20 minutes on the fast test season) has passed since the slot;
then any ticket still sealed loses. If fewer tickets were opened than the tier lines ask for, the
last tiers fill short: before the last draw, what they did not pay goes back to the pot; in the last
draw it is swept over every paid ticket of the season, the same per-ticket claim as the stall close
(`claimSweep`), and the winners found keep their tier's prize. A draw with no opened ticket is
cancelled and refunded. So the outcome of a draw whose keeper failed to open the picks turns on
whether anyone opened their own: none, and everyone is refunded; one, and that ticket wins its
tier's prize while every ticket left sealed loses. In the repo's model (10,000 wallets, a $10
ticket, $100,000 a draw) a lone opened ticket in draw 15 takes the normal tier-one prize of about
$284 and the other 9,999 lose their $10; the rest of that draw's roughly $71,000 of prizes goes back
to the pot, and in the last draw it is swept over the season's tickets, about 54 cents a ticket and
about $16 to a wallet that played every draw, rather than paid to the one ticket. Any one sealed
ticket makes the draw wait the whole grace, so a season whose keeper opens nothing settles every
draw an hour late if any buyer opens its own ticket (otherwise each draw is refunded), and a buyer
who keeps a ticket sealed holds settlement back for that hour. A lock that does not open to its
ticket's seal is left out by the opener (a reveal batch with one wrong entry would revert whole), so
such a ticket stays sealed and holds the draw for the whole grace in the same way.

Opening costs gas for every ticket, about 50,700 each in a batch of 100 (GAS.md), and all of it
has to land between picks closing and the grace running out (the cutoff plus the grace: 25 hours
as shipped, 30 minutes on the hourly pace): about 507 million gas for a draw of 10,000 and 5.6
billion for one of 111,111. A CRE workflow sending one 10-million-gas report a run would open
about 190 tickets a run, too few for a large draw on a fast pace, and the CRE workflow does not
open picks; `script/opener/open.mjs` sends batches of 100, so for a large field on a fast pace it
has to send many transactions at once, or buyers have to open their own tickets. The cutoff and
the grace are fixed at deploy, so they have to be set for the largest field the deployment
expects.

Refunding a draw unless every ticket is open was considered and not taken: a buyer could keep its
ticket sealed (locked to a round far off, or with a lock that does not match its seal), see the
price, then open it if it wins and leave it sealed to force a refund if it does not, a bet that
cannot lose, and doing it every draw would stall the season. A softer rule, refunding a draw when
fewer than half its tickets are opened, is a design option for a later version: one small buyer
could not trigger it, but a wallet holding over half a draw could. Anyone can open a draw's tickets
once picks close (the opener, or the play page's button for it), so the case it would cover needs
nobody at all to open them.

**27. Free tickets count towards the field limit.** `MAX_FIELD` bounds the tickets a draw takes,
free ones included, because every ticket has to be ranked at settlement. A crowd that all qualifies
for free tickets fills a draw sooner: at one ticket a wallet, 111,111 tickets is about 55,556 paid
and 55,555 free, and once the field is full, further buys are refused, and a buy that takes the
last place brings no free ticket. At the shipped settings that needs a draw of more than 55,000
paying wallets.

**28. A deployment may set winners up to a quarter of the field.** The shipped settings make a
tenth of the paid tickets winners; the constructor accepts tier shares adding to at most a quarter.
The prize money a draw pays does not grow with the number of winners, so each prize is smaller: at
the shipped prize shares and a quarter of 10,000 tickets winning, a bottom-tier prize runs from
$4.19 in draw 1 to $19.06 in draw 30 (from $14.67 to $66.72 at a tenth), under the $10 ticket for
most of the season, a win that pays back less than the ticket cost. A deployment that raises the
winner share would usually move prize share toward the bottom tier too. Settlement at the field
cap was measured at a quarter as well (GAS.md): the heaviest call is unchanged, because each call
stops at the same work budget, but a field of 111,111 takes 52 to 76 calls instead of 40 to 49.
Crediting looks at 100 tickets a report either way, so the number of credit reports does not
change; more of each report's tickets are winners.

**29. The pace limits the field.** A draw's tickets have to be bought, opened, settled and
credited within a draw interval, and each takes time: one keeper wallet opened about 400 tickets a
minute and credited about 300 on Base Sepolia and Arbitrum Sepolia, and the CRE workflow as built
credits 100 tickets every 3 minutes. So a fast pace serves a smaller field: with CRE as built, about
1,500 tickets a draw at an hourly pace, and with one keeper wallet about 9,500 (OPERATIONS,
"Choosing a field cap", has the measurements and every pace from an hour to three days). The
contract does not tie `MAX_FIELD` to the pace: it accepts any interval whose timings fit, and a draw
larger than its keeper can serve still settles, later. Two settings bear on it: an hour is the
shortest pace suggested here, and the field cap is set from the keeper's schedule as OPERATIONS
describes. More keeper wallets, a faster CRE schedule, or crediting more tickets per report raise
the figures; a busier chain lowers them.
