# Operations

The shipped settings, how winners are ranked, and how to build, deploy, start and run a BullsTF
season. Every call a season needs after the start is
open to any address; the owner's key is needed only to start the game and to withdraw the treasury.

## Build

    npm install                                  OpenZeppelin 4.9.6 and Chainlink 1.2.0
    forge install foundry-rs/forge-std@v1.16.2   the tag, not the latest
    forge build --sizes                          the shipping settings: paris, viaIR, 1 run

Tests and checks, from the repository root:

    FOUNDRY_PROFILE=test forge test                               the suite, optimizer off (quicker to compile)
    forge test                                                    the suite on the shipping compiler settings
    FOUNDRY_PROFILE=gas forge test -vv                            the gas figures in GAS.md
    FOUNDRY_PROFILE=gaslarge forge test -vv                       the field-cap figures in GAS.md
    FOUNDRY_PROFILE=fork forge test --match-path "test/fork/*"    against the real chains
    python3 sim/economics.py --check                              ECONOMICS.md and the README figures match the model
    python3 tools/mutate.py                                       the mutation check
    python3 tools/fragscan.py src/*.sol script/*.sol test/*.sol test/fork/*.sol test/gas/*.sol

The last line is a lint for comment blocks cut in half by editing. Under the test profile the fork
tests skip without RPC and the gas tests skip outside their own profiles, so the suite reports 134
passed and 5 skipped under either profile.

Built with forge 1.5.1 and solc 0.8.24; the suite also passes on forge 1.8.1, which warns that
`vm.lastCallGas` (used by the gas tests) is deprecated. Its replacement, `lastFrameGas`, is not in
forge 1.5.1, so the gas tests keep the older call. `foundry.toml` pins the EVM version and optimizer settings,
because both change the bytecode; verifying a deployment on a block explorer needs the same
settings, which building from `foundry.toml` gives.

## The shipped settings

| | BullsETHtf | BullsBTCtf | Demo |
|---|---|---|---|
| Chain | Base | Arbitrum One | Base Sepolia (test network) |
| Price feed | Chainlink ETH/USD `0x7104...Bb70` | Chainlink BTC/USD `0x6ce1...08e9` | Chainlink ETH/USD `0x4aDC...7cb1` |
| Prediction step | 1 cent | $1 | 1 cent |
| Highest prediction | $1,000,000 | $100,000,000 | $1,000,000 |
| Ticket | $10 USDC | $10 USDC | $10 test USDC |
| Season | 30 draws, 72 hours apart | same | same |
| Picks close | 24 hours before the slot | same | same |
| Treasury | 20% of each ticket | same | same |
| Draw one | 35% of the pot | same | same |
| Reseed | 10% of each draw but the last | same | same |
| Tiers | 1% / 3% / 6% of the field; 36% / 32% / 22% of the prize | same | same |
| Fewest tickets a draw runs with | 100 | same | 50 |
| Most tickets a draw takes | 111,111 | same | same |
| Tickets per wallet per draw | 1 | same | 5 |
| Sequencer check | on | on | off (Chainlink lists no sequencer feed for Base Sepolia) |
| Late-entry price | 2.25x from draw 21, for wallets with 10 or fewer draws | same | same |
| Stall | 14 days without a completed draw | same | same |
| Sales stop | 7 days after the last completed draw (not before draw one) | same | same |

Full addresses are in `script/BullsSettings.sol`, and `test/fork/Fork.t.sol` checks each one against
its chain. The demo's lower minimum and extra tickets per wallet let a small group keep draws
running; what the lower minimum costs is in ECONOMICS.md, "Demo settings".

## How winners are ranked

Tickets rank by distance from the settled price. The tier lines fall at 1%, 4% and 10% of the field,
each rounded up: the tickets inside the first line win tier one, those between the first and second
tier two, those between the second and third tier three. So about the closest 1% win tier one, the
next 3% tier two and the next 6% tier three, every tier has a winner in any field the game runs, and
in a field that does not divide evenly, rounding can add one winner (ECONOMICS.md, "Small fields and
rounding"). Every winner in a tier gets the same prize.

Ties do not stretch a tier, so the counts are exact:

- **Same prediction:** the ticket bought first ranks first. If two tickets on the same number
  straddle the tier-one line, the earlier one wins tier one and the later one tier two. This
  takes the edge off waiting until the last minute to copy the crowd.
- **Same distance, either side of the price** (only possible when the price falls exactly half
  way between two steps): the prediction below the price ranks first.

| Field | T1 | T2 | T3 | Winners |
|---:|---:|---:|---:|---:|
| 100 | 1 | 3 | 6 | 10 |
| 1,000 | 10 | 30 | 60 | 100 |
| 10,000 | 100 | 300 | 600 | 1,000 |
| 111,111 | 1,112 | 3,333 | 6,667 | 11,112 |

**The pigeonhole walk** ranks a field without sorting it: tickets go into a bucket per prediction,
two bitmaps mark which buckets are occupied, and settlement steps outward from the settled price
until it has passed the three tier lines. The work follows how many distinct predictions sit inside
the winning band, not how many tickets were sold: a field of 10,000 tickets spread around the price
settles in two calls, and the full 111,111 in 3 to 19 depending on how thinly the crowd has spread
itself (GAS.md). The highest prediction a ticket may carry is $1,000,000 for ETH and $100,000,000
for BTC, which bounds how far the walk can have to look.

## Deploy

`script/Deploy.s.sol` picks the settings by chain id: BullsETHtf on Base (8453), BullsBTCtf on
Arbitrum One (42161), the demo on Base Sepolia (84532). The demo needs test USDC, which Circle's
faucet gives out, and has no sequencer feed to check. The script reads `BENEFICIARY` from the
environment, checks that the feed's description and decimals are what the settings expect and,
where there is one, that the sequencer reports up, and only then deploys. SeasonArc is an
external library: forge places it through the deterministic CREATE2 deployer in the same
broadcast, and the script then checks that SeasonArc is at the address this build places it
and that the game is linked to it.

    BENEFICIARY=0x... forge script script/Deploy.s.sol --rpc-url <rpc> --broadcast --verify

Every `--broadcast` command in this file also needs a signer: `--account <name>` (a keystore
imported with `cast wallet import`), `--ledger`, or `--private-key`. `--verify` needs the
explorer's API key, in `ETHERSCAN_API_KEY` or `--etherscan-api-key`.

Before broadcasting, read `script/BullsSettings.sol` once more. Nothing in it can be changed after
deploy.

The constructor itself refuses a token, feed, sequencer feed or SeasonArc link with no code at its
address, so a mistyped address stops the deployment rather than producing a game that cannot
run.

After deploying, go through "Checking a deployment" below.

The deploying key is the owner. To hand ownership on, the owner calls `transferOwnership(next)` and
`next` calls `acceptOwnership()`; until then the old owner stays in charge.

## Checking a deployment

Anyone can check a BullsTF deployment against this repository on a block explorer, and a player
deciding whether to trust one should. The game links SeasonArc by `DELEGATECALL`, so the library's
code runs with the game's own money; a copy linked to a different library would look the same from
outside.

1. The explorer verifies the game's source against this repository's `src/BullsTF.sol`, built with
   the settings in `foundry.toml`.
2. The game's code links SeasonArc at the address this build places it, and the explorer verifies
   that address's source as `lib/dybl-primitives/sizing/season-arc/src/SeasonArc.sol` (SeasonArc
   1.1.6, commit `23c0357` of DYBL777/dybl-primitives).
3. `PRICE_FEED`, `SEQUENCER_FEED` and the token match the addresses in `script/BullsSettings.sol`
   for that chain, and Chainlink's [price feed addresses page](https://docs.chain.link/data-feeds/price-feeds/addresses)
   lists the feeds.
4. `BENEFICIARY`, `TICKET_PRICE`, `PRICE_STEP`, `TOTAL_DRAWS`, `MIN_FIELD` and the other settings
   read as `script/BullsSettings.sol` sets them.
5. Before the start, `solvency()` reads zero owed. Held reads zero too, unless someone has sent
   USDC to the contract.

## Start

The owner calls `startGame(firstSlot)`. `firstSlot` is draw one's settlement time, a Unix timestamp
at least 48 hours ahead (24 hours of buying plus the 24-hour pick cutoff) and at most 30 days ahead.
Every later slot is `firstSlot` plus a whole number of 72-hour intervals, so the choice fixes the
time of day every draw settles at. A time the feed is likely to update promptly is the better
choice, but any time works: the draw settles on the first round at or after it.

Until draw one resolves, the stall clock counts from one interval before the first slot (or from the
start, if that is later), so a first slot weeks ahead does not open the game to a stall close before
draw one can run.

## Each draw

**Settle.** Once the slot has passed, anyone runs:

    GAME=0x... forge script script/Settle.s.sol --sig "settle()" --rpc-url <rpc> --broadcast

It finds the first feed round at or after the slot by walking back from the latest round, calls
`settleDraw` with it, and calls `continueSettle` until the walk has finished. The search goes back
at most 20,000 rounds; a draw settled so late that its round is further back than that is settled
with `settleWith`, below. Before the game starts and after it ends, the script says so and does
nothing. If the draw has fewer than `MIN_FIELD` tickets (100; 50 on the demo) it calls
`settleDraw(0)`, which cancels and refunds the draw and reopens it. Before the slot, or before the
feed has published a round at or after it, the script does nothing and says why. Running it every
ten minutes is enough; running it more often costs nothing but the calls it makes.

**Credit.** Winners are credited by `settleTickets`. The script credits the winners and refunds in a
range of ticket ids and skips the rest, whose crediting would pay nothing:

    GAME=0x... forge script script/Settle.s.sol --sig "credit(uint256,uint256)" <from> <to> --rpc-url <rpc> --broadcast

A draw's tickets have consecutive ids: its first and last are in its `TicketBought` events. The
script reads each ticket before deciding, about three reads a ticket, so a large draw goes faster
split into several ranges. Crediting is optional for the game (a winner can credit its own ticket)
and a service to the players.

**If the sequencer is down** settlement reverts with `SequencerNotReady` until it has been back up
for an hour. Run the script again after that.

**If the feed was upgraded around the slot** the search can land on the wrong side of the
upgrade: it stops at the first round of the proxy's current phase, and if that came more than an
hour after the slot `settleDraw` refuses it with `BadRound`. The first round at or after the slot
is then in the previous phase. Its id is the previous phase's number in the top 16 bits and the
aggregator round in the low 64; walk that phase's rounds with `getRoundData` to the first whose
`updatedAt` is at or after the slot, and settle with it:

    GAME=0x... forge script script/Settle.s.sol --sig "settleWith(uint80)" <roundId> --rpc-url <rpc> --broadcast

If neither phase has an acceptable round, the draw cannot settle (KNOWN_ISSUES 6) and the game can
be closed 14 days after the slot.

**If the round is at the feed's bounds** `settleDraw` refuses the first round at or after the slot
with `BadRound` even though it is the right round: its answer is at or beyond the `minAnswer` or
`maxAnswer` of the aggregator behind the proxy (read them with `aggregator()` on the feed, then on
the address it returns). No later round of the same phase is accepted in its place, so the draw
cannot settle and the game can be closed 14 days after the slot (KNOWN_ISSUES 7).

**If the feed is silent** the script reports that there is no round at or after the slot yet. A draw
past its slot holding at least `MIN_FIELD` tickets waits up to 14 days from its slot; after that
anyone may close the game (below).

## Watching a season

| Read | What it says |
|---|---|
| `phase()` | PREGAME, OPEN, SETTLING (a walk is under way) or ENDED |
| `currentDraw()`, `currentEpoch()` | the draw number, and the attempt at it (a cancelled draw reruns as a new epoch) |
| `epochInfo(epoch)` | draw, status, slot, tickets, settled price, prize per winner by tier |
| `picksCloseAt()` | when buying shuts for the open draw |
| `boundaries(epoch)` | where each tier line fell: a prediction and a position in it |
| `tierOf(ticket)` | a ticket's tier and prize, once its draw has resolved |
| `quoteTicket(wallet)` | what that wallet pays for its next ticket |
| `solvency()` | what the contract holds against what it owes; `ok` false means it holds less |

Events: `GameStarted`, `EpochOpened`, `TicketBought`, `DrawSized` (amount and the SeasonArc
rule that decided it), `WalkProgress`, `DrawResolved` (prize per winner and winner counts),
`DrawCancelled`, `TicketSettled` (tier 0 to 2 a winner, 3 a losing ticket, 4 a refund),
`PrizeClaimed`, `TreasuryReleased`, `TreasuryWithdrawn`, `GameEnded`, `StalledOut`,
`SweepClaimed`, `ResidueClaimed`.

## The treasury

Each ticket's treasury share is held in escrow until its draw resolves, then released to
`treasuryBalance`. The owner withdraws released treasury with
`withdrawTreasury(amount, recipient)` at any time. Escrow is not withdrawable: if its draw is
cancelled or stalled, it goes back to the buyers with their tickets.

## The end of a season

When the last draw resolves the game is ENDED. Credit the winners as for any draw. What rounding
left in the pot is owed to the beneficiary; anyone may call `claimResidue()` to send it, together
with anything sent to the contract uninvited. Withdraw the treasury. Credited prizes stay claimable
for as long as the contract exists.

## If the game stalls

If no draw completes for 14 days, anyone may call `closeStalledGame()`. Not while a settlement is
under way (`phase()` reads SETTLING): finish it with `continueSettle()` first. An open draw with at
least `MIN_FIELD` tickets must wait until 14 days after its own slot, whether or not the slot has
come. The close refunds the open draw (credit its tickets as for any refund), and shares what is
left in the pot equally per ticket among every ticket of the draws that resolved: each wallet takes
its share with `claimSweep()`. What does not divide evenly goes to the beneficiary.

Ticket sales stop 7 days after the last completed draw, so a game that is not being settled
stops taking money well before it can be closed. Before the first draw completes, sales do not
stop.

The guard for a full draw is there so that its likely losers cannot refund themselves in place of
a settlement anyone could have run. The wait is bounded, so a feed or a sequencer that does not
recover holds the money no longer than that. The 14 days count from the last completed draw, or
before the first, from one interval before the first slot (or from the start, if that is later),
so a first slot set weeks ahead does not let anyone close the game before draw one can run.
