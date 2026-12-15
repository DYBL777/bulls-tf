# Operations

The shipped settings, how winners are ranked, and how to build, deploy, start and run a BullsTF
season. Every call a season needs after the start is
open to any address; the owner's key is needed only to start the game and to withdraw the treasury.

## Build

    npm install                                  OpenZeppelin 4.9.6 and Chainlink 1.2.0
    forge install foundry-rs/forge-std@v1.16.2   the tag, not the latest
    forge build --sizes                          the shipping settings: paris, viaIR, 1 run

Tests and checks, from the repository root:

    forge test                                                    the suite on the shipping compiler settings
    FOUNDRY_PROFILE=test forge test                               the suite, optimizer off; two gas limits are held only on the shipping settings (SECURITY.md)
    FOUNDRY_PROFILE=gas forge test -vv                            the gas figures in GAS.md
    FOUNDRY_PROFILE=gaslarge forge test -vv                       the field-cap figures in GAS.md
    FOUNDRY_PROFILE=fork forge test --match-path "test/fork/*"    against the real chains
    python3 sim/economics.py --check                              ECONOMICS.md and the README figures match the model
    python3 tools/mutate.py                                       the mutation check
    python3 tools/fragscan.py src/*.sol script/*.sol test/*.sol test/fork/*.sol test/gas/*.sol cre/contracts/*.sol cre/script/*.sol
    (cd cre/workflow && bun install && bun test)                  the CRE workflow's tests (needs bun)

On GitHub, `.github/workflows/test.yml` runs both suites, the economics check, the season traces,
the comment lint, the opener's check (`script/opener/test.mjs`) and the CRE workflow's tests on
every push to main; the fork suite, the gas figures and the mutation check run by hand. The
`fragscan.py` line is a lint for comment blocks cut in half by editing. On forge 1.8.1, run the
suite with `--force` after editing `src/`: a test run after an edit inside a function body was seen
to pass against the old build there (forge 1.5.1 rebuilt it). `tools/mutate.py` always uses
`--force`. Without RPC the fork tests skip, and the gas tests skip outside their own profiles, so
under the default profile the suite reports 261 passed and 7 skipped.

Built with forge 1.5.1 and solc 0.8.24; the suite also passes on forge 1.8.1, which warns that
`vm.lastCallGas` (used by the gas tests) is deprecated. Its replacement, `lastFrameGas`, is not in
forge 1.5.1, so the gas tests keep the older call. `foundry.toml` pins the EVM version and optimizer
settings, because both change the bytecode; verifying a deployment on a block explorer needs the
same settings, which building from `foundry.toml` gives.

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
| Draw one | 50% of the pot | same | same |
| Reseed | 10% of each draw but the last | same | same |
| Tiers | 1% / 3% / 6% of the field; 36% / 32% / 22% of the prize | same | same |
| Fewest tickets a draw runs with | 100 | same | 50 |
| Most tickets a draw takes | 111,111 | same | same |
| Tickets per wallet per draw | 1 | same | 5 |
| Sequencer check | on | on | off (Chainlink lists no sequencer feed for Base Sepolia) |
| Ticket price | one price all season, no late-entry price | same | same |
| Free tickets | from 11 draws played, one with each paid ticket, up to the wallet's usual buy (at most 20; one, at one ticket a wallet) | same | same, so up to five at five tickets a wallet |
| Picks | sealed when bought; no changes | same | same |
| Opening wait | settlement waits up to 1 hour past the slot for every ticket to be opened | same | same |
| Stall | 14 days without a completed draw | same | same |
| Sales stop | 7 days after the last completed draw (not before draw one) | same | same |

Full addresses are in `script/BullsSettings.sol`, and `test/fork/Fork.t.sol` checks each one against
its chain. The demo's lower minimum and extra tickets per wallet let a small group keep draws
running; what the lower minimum costs is in ECONOMICS.md, "Demo settings".

## How winners are ranked

Only opened tickets are ranked (see "Sealed picks" below). Tickets rank by distance from the
settled price. The tier lines fall at 1%, 4% and 10% of the paid field, each rounded down, with at
least one winner in each tier: the tickets inside the first line win tier one, those between the
first and second tier two, those between the second and third tier three. So the closest 1% win tier
one, the next 3% tier two and the next 6% tier three, and in a small field that does not divide
evenly a tier can hold a winner more or fewer than its share (ECONOMICS.md, "Small fields and
rounding"). Every winner in a tier gets the same prize.

Ties do not stretch a tier, so the counts are exact:

- **Same prediction:** the ticket bought first ranks first. If two tickets on the same number
  straddle the tier-one line, the earlier one wins tier one and the later one tier two. This
  orders tickets by ticket id, which is buying order; a free ticket comes right after the paid
  ticket it came with.

- **Same distance, either side of the price** (only possible when the price falls exactly half
  way between two steps): the prediction below the price ranks first.

Free tickets are ranked like any other ticket, but the tier lines are counted on paid tickets only:
a draw of 10,000 paid tickets has 1,000 winners however many free tickets it holds.

| Field | T1 | T2 | T3 | Winners |
|---:|---:|---:|---:|---:|
| 100 | 1 | 3 | 6 | 10 |
| 1,000 | 10 | 30 | 60 | 100 |
| 10,000 | 100 | 300 | 600 | 1,000 |
| 111,111 | 1,111 | 3,333 | 6,667 | 11,111 |

**Sealed picks.** A buy posts `sealedPicks`, keccak256(abi.encode(buyer, prediction, secret)), and
`locked`, the prediction and secret encrypted to a drand round after picks close; the contract keeps
the seal and puts `locked` in the `TicketBought` event without reading it. The buyer may open its
own ticket with `reveal` at any time while the draw is open. Once picks close, anyone may: the
keeper fetches the drand key for the round, decrypts each ticket's lock and calls `reveal(ids,
predictions, secrets)`. `script/opener` does both halves: `lock.mjs` makes a buy's seal and lock,
and `open.mjs` opens a draw's sealed tickets once picks close ("Open the picks" below). Its lock is
a drand quicknet time lock (tlock, as `tlock-js` makes it) of abi.encode(uint256 prediction, bytes32
secret), armored, to the first round published after picks close plus a minute's margin (a round at
the close itself would be published up to one drand period before it), passed as `locked` in UTF-8
bytes; `node test.mjs` there checks the round against every close time in a period and a seal, lock
and open round trip. The contract does not depend on this format, but a client that locks another
way needs its own opener, and a lock to an earlier round makes its pick readable before buying
shuts. A draw settles once every ticket is open, or once `REVEAL_GRACE` has passed since its slot; a
ticket still sealed then stays in the field (it counts for the draw's size and its winner numbers)
but cannot win. If fewer tickets were opened than the tier lines ask for, the last tiers fill short:
before the last draw their unpaid share goes back to the pot, and in the last draw it is swept over
every paid ticket of the season (KNOWN_ISSUES 26). A draw with no opened ticket is cancelled and
refunded. A buy with a zero seal buys in the open, on the wallet's last opened paid pick.

**The pigeonhole walk** ranks a field without sorting it: opened tickets go into a bucket per
prediction, two bitmaps mark which buckets are occupied, and settlement steps outward from the
settled price until it has passed the three tier lines. A scan of the draw's ticket ids then finds,
for each line, the last winner inside its bucket. The walk's work follows how many distinct
predictions sit inside the winning band, and the scan's how many tickets the draw sold, each
charged against WALK_BUDGET: a field of 10,000 tickets spread around the price settles in 6
calls, and the full 111,111 in 40 to 49 depending on how thinly the crowd has spread itself
(GAS.md). The highest prediction a ticket may carry is $1,000,000 for ETH and $100,000,000 for
BTC, which bounds how far the walk can have to look.

## Choosing a field cap

`MAX_FIELD` is the most tickets one draw accepts, free tickets included: 111,111 as shipped. It is
set at deploy, cannot be changed afterwards, and the constructor accepts 1 to 1,111,110. A buyer who
arrives when the draw is full gets `FieldFull` and can buy for the next draw. Any number of wallets
can play across a season; the cap limits one draw. The fewest tickets a draw runs with (`MIN_FIELD`)
and the most one wallet may hold in a draw (`MAX_TICKETS_PER_WALLET`) are set at deploy too. The cap
is a limit, not a forecast: a game whose crowd stays below it runs and pays as that smaller crowd
does.

**Opening, settling and crediting all grow with the field.** Measured on the mocks (GAS.md), no
settlement call at 10,000 or 111,111 tickets went above 3.6 million gas (the heaviest call measured
anywhere, 6.9 million, is a small field parked at the ceiling). Since picks are sealed, settling
scans the draw's ticket ids, so its number of calls grows with the tickets sold. Crediting
(`settleTickets`, which the keeper runs 100 tickets at a time) looks at every ticket too. At the
shipped CRE schedule, one report a run every 3 minutes:

    tickets a draw   settlement calls            credit reports   settling, every 3 min   crediting, every 3 min
    10,000           6                           100              18 minutes              5.0 hours
    111,111          40 to 49                    1,112            2.0 to 2.5 hours        55.6 hours
    250,000          103                         2,500            about 5.2 hours         125 hours
    500,000          179                         5,000            about 9 hours           250 hours
    1,111,110        about 365 (estimated)       11,112           about 18 hours          556 hours

The 250,000 and 500,000 rows were settled on this version (GAS.md); the ceiling is extrapolated
from them, because a whole draw at the ceiling needs more memory than the test machine had. Opening comes before all of this. It may
start when picks close and has until the opening wait runs out, `PICK_CUTOFF + REVEAL_GRACE`: 25
hours as shipped, 50 minutes on the three-hourly pace and 30 on the hourly. At about 50,700 gas a
ticket, a draw of 10,000 takes about 507 million gas and one of 111,111 about 5.6 billion.
`script/opener/open.mjs` sends batches of 100 (about 5 million gas each): about 100 transactions
for 10,000 tickets and 1,112 for 111,111, one every 81 seconds across the shipped window, so a
large field on a fast pace needs many sent at once, or buyers opening their own. The CRE workflow
does not open picks: at one 10-million-gas report every 3 minutes it would open about 190 tickets
a report, and 10,000 tickets would take about 2.6 hours (KNOWN_ISSUES 26).

**How long each has.** Buying for the next draw opens when a draw has settled, and the next draw
keeps its slot only if `PICK_CUTOFF + MIN_PICK_WINDOW` still lies ahead of it; otherwise it moves a
whole `DRAW_INTERVAL` later. So settling has `DRAW_INTERVAL - PICK_CUTOFF - MIN_PICK_WINDOW`, 24
hours at the shipped timings, less the opening wait when a ticket is left sealed (an hour as
shipped, so 23 hours), which every row above meets. Crediting has no deadline: winners can credit
their own tickets (`settleTickets` is open to anyone) and claim at any time. But crediting that
outlasts a draw interval leaves a backlog that grows draw after draw, so it decides how large a cap
a keeper's schedule can serve.

**If crediting stops moving.** The CRE keeper credits in ticket order from its cursor
(`creditCursor()` on the receiver). If the cursor stops advancing while winners are owed, anyone can
credit tickets directly: `script/Settle.s.sol` credits a draw's winners in batches of 200, and
`settleTickets` takes any list of ticket ids. Tickets credited this way are passed over when the
cursor reaches them, so the keeper carries on from where it is once the cause is fixed.

**The suggestion (not a rule of the contract):** a full draw at the cap should be credited within 70
to 80% of a draw interval at the keeper's schedule, leaving 20 to 30% for settling, a missed run or
a slow chain. At 72 hours and a run every 3 minutes the keeper sends about 1,430 credit reports a
draw, 143,000 tickets; the shipped 111,111 is 78% of that. The agent paces in VARIANTS.md follow the
same rule (1,500 hourly, 4,500 three-hourly, both 75%). CRE allows a run every 30 seconds, six
times as many: about 860,000 tickets in 72 hours, so a cap near 650,000. Then set the cap above the
largest crowd expected in a draw, so that the expected peak is 70 to 80% of it.

**What each pace can take, measured.** On 14 December 2026 one draw each on Base Sepolia (2,000
tickets) and Arbitrum Sepolia (1,575) was bought, opened, settled and credited by one keeper wallet
running `script/opener/open.mjs` and `script/Settle.s.sol`:

    step                                   Base Sepolia              Arbitrum Sepolia
    a sealed buy                           176,400 gas               176,400 gas
    opening, one keeper                    about 420 tickets a min   about 410 tickets a min
    settling, from the draw time           1 min 49 s                1 min 43 s
    crediting, one keeper, batches of 200  about 305 tickets a min   about 325 tickets a min

Those buyers' predictions sat within 40 price steps of each other, so many shared a pick and
opening cost about 17,600 gas a ticket; a crowd spread wider costs up to about 50,700 (above), which
makes each batch larger but needs no more transactions. The keeper's speed is set by its one wallet
sending one transaction at a time, not by the chain; opening and crediting are open to anyone and
can be split by ticket range, so two wallets do about twice as much.

From those rates, with opening given about 40% of a draw interval and crediting 75% (the rule
above), the tickets a draw can safely take at each pace, by who does the work:

    draw interval   CRE as built         CRE every 30 s   one keeper wallet   chain, per 1M gas/s
                    (3 min, 100 a run)                    (opens and credits)  given to the game
    1 hour          1,500                9,000            9,500               10,000
    3 hours         4,500                27,000           28,500              30,000
    6 hours         9,000                54,000           57,500              61,000
    12 hours        18,000               108,000          115,000             122,000
    1 day           36,000               216,000          230,000             244,000
    3 days          108,000              about 650,000    about 690,000       about 734,000

The last column is how many 176,400-gas buys fit in half the interval for each million gas a second
of the chain's capacity the game can count on: Base offers about 200 million a second in all and
Arbitrum One aims for 7 to 10 million, but how much of either a game gets depends on everything else
on the chain, which a test network cannot show. The safe figure for a set-up is the smallest that
applies to it: with CRE as built, about 1,500 tickets a draw at an hourly pace on either chain.
The contract accepts any interval whose timings fit (above `PICK_CUTOFF + REVEAL_GRACE +
MIN_PICK_WINDOW`, so draws half an hour apart were run on Base Sepolia); an hour is the shortest
pace suggested here, since at half an hour the late feed rounds seen on Base Sepolia moved two or
three draws a season to the next slot (KNOWN_ISSUES 29).

**What a larger cap does to the money.** The figures below are a model (`sim/field_cap.py`, which
runs `run()` from `sim/bulls.py`): the shipped settings, 30 draws, every draw full, one $10 ticket
per wallet.

    tickets   sales      back to players   treasury   top prize per winner   bottom prize per winner   peak pot
    a draw    a season                                draw 1 to draw 30      draw 1 to draw 30
    10,000    $3.0M      $2.4M (80.0%)     $600k      $144.00 to $655.06     $14.67 to $66.72          $511k
    111,111   $33.3M     $26.7M (80.0%)    $6.7M      $144.01 to $655.12     $14.67 to $66.72          $5.7M
    500,000   $150.0M    $120.0M (80.0%)   $30.0M     $144.00 to $655.06     $14.67 to $66.72          $25.6M
    1,000,000 $300.0M    $240.0M (80.0%)   $60.0M     $144.00 to $655.06     $14.67 to $66.72          $51.1M

- **The prize per winner hardly moves with the size of a steady crowd.** Every tier is a fixed
  share of the field, so a bigger crowd has more winners, not bigger prizes.
- **The pot held mid-season grows with the crowd**, to about $51M at 1,000,000 tickets a draw. That
  is money in one contract, which is worth weighing against the audit and the keeper.
- `sim/field_cap.py` takes any crowd size and season length (`python3 sim/field_cap.py 250000`,
  `--draws 52`).

## Deploy

`script/Deploy.s.sol` picks the settings by chain id: BullsETHtf on Base (8453), BullsBTCtf on
Arbitrum One (42161), the demo on Base Sepolia (84532). The demo needs test USDC, which Circle's
faucet gives out, and has no sequencer feed to check. The script reads `BENEFICIARY` from the
environment, checks that the feed's description and decimals are what the settings expect and,
where there is one, that the sequencer reports up, and only then deploys. It asks the chain's node
to make those three reads (`eth_call`) rather than making them in forge's local EVM: the local EVM
follows this build's `evm_version` (paris), and some of Chainlink's current feed code uses newer
instructions, which the local EVM refuses with `NotActivated` (Base's ETH/USD feed did in November
2026). The game's own bytecode stays paris; only these reads leave the local EVM. SeasonArc is an
external library, and the game is linked to one address for it (`libraries` in `foundry.toml`):
`0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1`, where the shipping copy lands through the
deterministic CREATE2 deployer with a zero salt. If the chain does not have it yet, the deploy
places it in the same broadcast, from the creation code recorded in `script/SeasonArcCopy.sol`;
the script then checks that SeasonArc's code there carries the pinned instructions and that the
game is linked to it.

The same SeasonArc source can compile to different code depending on what forge compiled with it:
a change to the keeper receiver, which sorts before the library, turned the 1,310-byte build into
a 1,464-byte one, from a wiped tree. So the compiled SeasonArc is not deployed. The deploy, and
every test, place the recorded 1,310-byte copy (`script/SeasonArcCopy.sol`, through
`BullsSettings.deploy`), so the code tested is the code shipped. The script pins that copy's
instructions: the hash of its code with the compiler's metadata trailer left off
(`SEASON_ARC_INSTRUCTIONS`, `0xc4f7e21e0da4c59421372ffc0770135c73369dd7d2498c115b6a0281c0b6b2fb`),
checked before anything is sent and again on the deployed copy. The trailer is left off because it
records file paths and remappings, which can differ between machines and forge versions while the
instructions do not. Keep the `libraries` line in `foundry.toml`: a build without it leaves the
game unlinked, and the script refuses it.

    forge clean
    BENEFICIARY=0x... forge script script/Deploy.s.sol --rpc-url <rpc> --broadcast --verify

Every `--broadcast` command in this file also needs a signer: `--account <name>` (a keystore
imported with `cast wallet import`), `--ledger`, or `--private-key`. `--verify` needs the
explorer's API key, in `ETHERSCAN_API_KEY` or `--etherscan-api-key`. A wallet that is an EIP-7702
"smart account" (MetaMask offers this) may have only one transaction pending at a time; Base
Sepolia refused the rest with "in-flight transaction limit reached for delegated accounts". Add
`--slow`, which sends each transaction only after the one before it is mined.

Before broadcasting, read `script/BullsSettings.sol` once more. Nothing in it can be changed after
deploy.

The constructor itself refuses a token, feed, sequencer feed or SeasonArc link with no code at its
address, so a mistyped address stops the deployment rather than producing a game that cannot
run.

After deploying, go through "Checking a deployment" below.

The deploying key is the owner. To hand ownership on, the owner calls `transferOwnership(next)` and
`next` calls `acceptOwnership()`; until then the old owner stays in charge.

### Keys

The game's owner can start the game, once, and withdraw released treasury; the CRE receiver's owner
can change its forwarder and its workflow pins. No owner call reaches the pot, a prize or credited
money, so a stolen owner key risks the released treasury not yet withdrawn and, for the receiver,
the CRE keeper stopping (the calls go on by hand or from any address). SECURITY.md "Trust" has the
detail.

- On a test network a single keystore key is enough.
- On a live network, deploy from a hardware wallet (`--ledger`), then move ownership of the game
  and of the receiver to a multisig such as a Safe: the deployer calls `transferOwnership(safe)` and
  the Safe calls `acceptOwnership()`. Do this before `startGame`, so starting the game and every
  treasury withdrawal need the Safe's signers.
- Check it on the explorer: `owner()` reads the Safe and `pendingOwner()` reads zero, on the game
  and on the receiver.
- Withdrawing treasury regularly keeps what any one key could take small.

## Checking a deployment

Anyone can check a BullsTF deployment against this repository on a block explorer, and a player
deciding whether to trust one should. The game links SeasonArc by `DELEGATECALL`, so the library's
code runs with the game's own money; a copy linked to a different library would look the same from
outside.

1. The explorer verifies the game's source against this repository's `src/BullsTF.sol`, built with
   the settings in `foundry.toml`.
2. The game's code links SeasonArc at the address the deployment printed, and the explorer
   verifies that address's source as `lib/dybl-primitives/sizing/season-arc/src/SeasonArc.sol`
   (SeasonArc 1.1.6, identical to `sizing/season-arc` at commit `2b37e72` of
   DYBL777/dybl-primitives, its `src/SeasonArc.sol` unchanged since `23c0357`). Its code, without
   the metadata trailer (the last two bytes give the trailer's length; drop that many bytes plus
   two), hashes to `0xc4f7e21e0da4c59421372ffc0770135c73369dd7d2498c115b6a0281c0b6b2fb`, the
   value the deploy script pins and the one SeasonArc's own README lists for 1.1.5 and 1.1.6
   ("Checking a linked copy", in
   [DYBL777/dybl-primitives](https://github.com/DYBL777/dybl-primitives/tree/main/sizing/season-arc)).
   A deployment from this repository links SeasonArc at
   `0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1` on every chain, and the whole code's hash
   (`cast codehash <address>`) is
   `0x8e11285b4dbff25df6f5b201ef3f5ae194cf2c6bcbf9cd903db116dd7d7e89c7`, the recorded copy in
   `script/SeasonArcCopy.sol`. The library built in its own repository records other paths, so it
   has the same instructions under another hash.
3. `PRICE_FEED`, `SEQUENCER_FEED` and the token match the addresses in `script/BullsSettings.sol`
   for that chain, and Chainlink's [price feed addresses page](https://docs.chain.link/data-feeds/price-feeds/addresses)
   lists the feeds.
4. `BENEFICIARY`, `TICKET_PRICE`, `PRICE_STEP`, `TOTAL_DRAWS`, `MIN_FIELD`, `OPENING_BPS`, the
   free-ticket rules (`FREE_FROM`, `FREE_MAX`, `FREE_STEP`) and the other settings read as
   `script/BullsSettings.sol` sets them.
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

**Open the picks.** Once picks close, the drand round the picks were locked to has been published.
Anyone may then call `reveal(ids, predictions, secrets)` for the draw's sealed tickets, decrypting
each ticket's `locked` from its `TicketBought` event with that round's key; a ticket already open
is skipped, and a wrong prediction or secret reverts the whole call. The opener does this:

    cd script/opener && npm install
    KEEPER_KEY=0x... node open.mjs <rpc> <game>

It finds the block the open draw began in (its `EpochOpened` event, read back from the newest block;
a block given as a third argument is used instead and must be at or before it), reads the draw's
`TicketBought` events from there, skips tickets already open, decrypts each lock, checks it against
the ticket's seal and range, and sends `reveal` for each batch of 100 as soon as it is full,
fetching each round's beacon once. A draw whose paid field is under the minimum once picks have
closed will be refunded, so the opener opens nothing in it. It reads events in windows the node
accepts (`script/opener/logs.mjs`): some public nodes refuse a wide range (Base Sepolia's own node
takes 200 blocks a request), so a refused window is halved, from 2,000 blocks, until the node takes
it, and requests are spaced so a node that limits its request rate (Base Sepolia's own: 25 a second)
does not turn them away; one it does turn away is sent again after a pause. A lock that does not
decrypt yet, or does not match its seal (a client's mistake, or on purpose), or a sealed ticket with
no lock at all, is left out and counted as left sealed, so one bad ticket cannot stop the batch:
that ticket stays sealed, cannot win, and holds the draw for the whole grace. Run it again until it
reports `left sealed 0`. The CRE workflow does not open picks, so the opener runs alongside it
(KNOWN_ISSUES 23). A draw whose tickets are all open settles at its slot; otherwise it waits
`REVEAL_GRACE` past the slot (an hour as shipped), and a ticket still sealed then cannot win.

**Settle.** Once the slot has passed and every ticket is open, or the opening wait has run, anyone
runs the line below; run earlier, it says what it is waiting for and sends nothing:

    GAME=0x... forge script script/Settle.s.sol --sig "settle()" --rpc-url <rpc> --broadcast --evm-version cancun

`--evm-version cancun` is for forge's local run of the script, not for anything deployed: the
script and the settlement it rehearses read the price feed, and some of Chainlink's current feed
code uses instructions newer than the paris setting in `foundry.toml`, which forge's local EVM then
refuses with `NotActivated` before anything is sent. Without the flag, `settle()` against Base's
ETH/USD feed failed that way in November 2026; with it, it found the right round. The keeper script
deploys nothing, so building it for cancun changes no deployed code; run `forge clean` before the
next deploy, as "Deploy" says. The same flag goes on the other commands in this section.

It finds the first feed round at or after the slot by walking back from the latest round, calls
`settleDraw` with it, and calls `continueSettle` until the walk has finished. The search goes back
at most 20,000 rounds; a draw settled so late that its round is further back than that is settled
with `settleWith`, below. Before the game starts and after it ends, the script says so and does
nothing. If the draw has fewer than `MIN_FIELD` tickets (100; 50 on the demo) it calls
`settleDraw(0)`, which cancels and refunds the draw and reopens it; it does the same for a played
draw in which no ticket was opened once the wait has run. Before the slot, or before the feed has
published a round at or after it, the script does nothing and says why. Running it every ten minutes
is enough; running it more often costs nothing but the calls it makes.

**Credit.** Winners are credited by `settleTickets`. The script credits the winners and refunds in a
range of ticket ids and skips the rest, whose crediting would pay nothing:

    GAME=0x... forge script script/Settle.s.sol --sig "credit(uint256,uint256)" <from> <to> --rpc-url <rpc> --broadcast --evm-version cancun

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
`updatedAt` is at or after the slot, and settle with it. It is accepted only if it was published
before the current phase's first round (round 1 of that phase):

    GAME=0x... forge script script/Settle.s.sol --sig "settleWith(uint80)" <roundId> --rpc-url <rpc> --broadcast --evm-version cancun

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

## Driving a season with CRE

Nothing in the game needs it: settling, carrying a settlement on and crediting tickets are open to
any address, and `script/Settle.s.sol` does all three. `cre/` is an optional alternative, a
Chainlink Runtime Environment (CRE) workflow that makes the same calls on a schedule. The steps are
in `cre/README.md`; in short:

- A workflow reaches a contract only through a receiver. Deploy `BullsKeeperReceiver` for the game
  with Chainlink's forwarder address for the chain. On Base Sepolia the simulator and the deployed
  network use different forwarders, and the owner moves the receiver between them with
  `setForwarder`. The receiver holds no funds, and the game treats it as any other caller.
- Chainlink's forwarder (from release 1.3.0 of its contracts) delivers only to a receiver that
  declares itself through ERC-165, which `BullsKeeperReceiver` does. `test/Forwarder.t.sol` runs
  the receiver behind that forwarder and the older 1.2.0 one.
- Each run, the workflow reads `nextAction()` on the receiver and sends at most one report: settle
  (naming the feed round it found), carry the settlement on, or credit up to 100 tickets.
- Once a workflow is deployed, and before it runs unattended, pin it with
  `setExpectedWorkflowId` (and, if wanted, `setExpectedWorkflowOwner`): with both unset, any
  workflow on the shared forwarder can send reports to the receiver. A workflow's ID changes
  whenever its code or config changes, so set the pin again after every redeploy, or the receiver
  refuses the new workflow's reports. Leave both unset while
  simulating: the simulator's forwarder sends no workflow metadata.
- Simulating needs a CRE account. Deploying a workflow needs Chainlink's approval for the
  organisation (`cre account access`).
- `cre/script/FastSeason.s.sol` runs the Base Sepolia demo on a clock 24 times faster (a draw every
  3 hours, six draws) with a mintable test token, to try the workflow on a real feed in a day.
- If the workflow stops, the keeper script or any address makes the same calls, and the 14-day stall
  rule applies as before (KNOWN_ISSUES 23).

## Watching a season

| Read | What it says |
|---|---|
| `phase()` | PREGAME, OPEN, SETTLING (a walk is under way) or ENDED |
| `currentDraw()`, `currentEpoch()` | the draw number, and the attempt at it (a cancelled draw reruns as a new epoch) |
| `epochInfo(epoch)` | draw, status, slot, tickets, settled price, prize per winner by tier |
| `picksCloseAt()` | when buying shuts for the open draw |
| `boundaries(epoch)` | where each tier line fell: a prediction and the last ticket id inside the line there |
| `pickOf(ticket)` | a ticket's opened prediction, or zero while it is sealed |
| `revealedIn(epoch)` | tickets in a draw whose pick is known: opened, or bought in the open |
| `tierOf(ticket)` | a ticket's tier and prize, once its draw has resolved |
| `quoteTicket(wallet)` | the ticket price, the same for every wallet all season |
| `freeTicketsFor(wallet)` | free tickets that wallet may still get in the open draw, one with each paid buy |
| `freeTicketsIn(epoch)` | free tickets in a draw (not counted for sizing or the tier lines) |
| `solvency()` | what the contract holds against what it owes; `ok` false means it holds less |

Events: `GameStarted`, `EpochOpened`, `TicketBought`, `PicksRevealed`, `DrawSized` (amount and the SeasonArc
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
with anything sent to the contract uninvited. Withdraw the treasury. If the last draw's tiers filled
short, each wallet also takes its per-ticket share with `claimSweep()`, as after a stall
(KNOWN_ISSUES 26). Credited prizes stay claimable for as long as the contract exists.

## If the game stalls

If no draw completes for 14 days, anyone may call `closeStalledGame()`. Not while a settlement is
under way (`phase()` reads SETTLING): finish it with `continueSettle()` first. An open draw with at
least `MIN_FIELD` tickets must wait until 14 days after its own slot, whether or not the slot has
come. The close refunds the open draw (credit its tickets as for any refund), and shares what is
left in the pot equally per ticket among every paid ticket of the draws that resolved: each wallet takes
its share with `claimSweep()`. What does not divide evenly goes to the beneficiary.

Ticket sales stop 7 days after the last completed draw, so a game that is not being settled
stops taking money well before it can be closed. Before the first draw completes, sales do not
stop.

The guard for a full draw is there so that its likely losers cannot refund themselves in place of
a settlement anyone could have run. The wait is bounded, so a feed or a sequencer that does not
recover holds the money no longer than that. The 14 days count from the last completed draw, or
before the first, from one interval before the first slot (or from the start, if that is later),
so a first slot set weeks ahead does not let anyone close the game before draw one can run.
