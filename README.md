# BullsTF

A price-prediction game on USDC with a fixed season and prizes paced by SeasonArc. Each draw,
players predict where a Chainlink price feed will settle, and the closest tickets win, in three
tiers: winners number a tenth of the paid tickets, and with free tickets in play about 7 to 8% of
all tickets win when a fifth to two-fifths of wallets are loyal (ECONOMICS.md). Prizes are sized to
rise across a 30-draw season, and the last draw pays out everything that is left.

    BullsETHtf   ETH/USD on Base, predictions to the cent
    BullsBTCtf   BTC/USD on Arbitrum One, predictions to the dollar
    demo         BullsETHtf on Base Sepolia (a test network), sized for a small group

0.5.0 (sealed picks) tested on Base Sepolia and Arbitrum Sepolia. Not audited, not on mainnet. The
full status is near the end.

## Why it exists

Every game that holds a pot has to decide how much to pay out each draw. What BullsTF works
towards is simple for players: prizes worth winning from the first draw, rising as the season
goes, and the whole pot paid out by the last one. Prize games commonly run into three problems:

1. **A person sets the prize.** Someone picks a payout, and the pot runs out early or is left
   over. In BullsTF the contract sizes each draw from the money it holds and the draws left; no
   person sets a prize, and the season ends paid out.
2. **Late money raids the richest draws.** When prizes rise, a wallet can skip the start and buy
   only the late draws. BullsTF rewards staying instead: from 11 draws played, each paid ticket a
   wallet buys brings a free one with it, so late money meets two tickets for every loyal wallet's
   one, at the same price.
3. **Prizes fall when the crowd shrinks.** A smaller field brings in less money. In BullsTF the
   prize is shared by fewer, so in our runs what each ticket could win did not fall when players
   left.

**SeasonArc paces the payout.** For a season with a known last draw, it works out each draw how
much can be paid so that prizes keep rising and the pot is spent by the end. Nothing is forecast
beyond this draw's income carrying on: if the crowd grows or shrinks, the next answer changes and
the season still aims at the same ending.
[sizing/season-arc](https://github.com/DYBL777/dybl-primitives/tree/main/sizing/season-arc)

**One library, more than one game.** SeasonArc was written for Lettery TF, a weekly lottery, and
BullsTF is the second game to link it: predictions in place of picked characters, winners ranked
by distance in place of matches, other chains, and the same SeasonArc source, unedited. BullsTF
joins the prediction game of [BullsEthCRE](https://github.com/DYBL777/BullsEthCRE), kept as a
frozen reference, to Lettery TF's season framework, and is built and tested as a complete game in
its own right.

## What is different

Figures are for 10,000 wallets, one $10 ticket each, every draw: $100,000 in ticket sales a draw,
$80,000 after the treasury share, $3,000,000 across the season.

- **Prizes rise across the season.** Draw one is sized at $40,000, draw 29 at $155,971, and the
  last draw at the whole pot, $163,764: about 4.1 times the first.
- **When players leave, what each ticket can win holds up.** A draw's prize can fall as the field
  shrinks, but it is shared by fewer. In our runs, at every opening the contract accepts, no draw's
  prize per ticket was below the one before when players only left: 256 fuzzed seasons in every
  run of the suite and 10,000 in a longer run (`--fuzz-runs 10000`), from a trickle of leavers to
  most of the field leaving at once. In a small field, whole-number winner counts can still dip
  one tier's prize per winner (KNOWN_ISSUES 12).
- **Exact winner counts.** The closest 1% win tier one, the next 3% tier two, the next 6% tier
  three, each rounded down with at least one winner a tier. Ties do not stretch a tier: on the same
  number, the earlier ticket ranks first.
- **Sealed picks.** A prediction is sealed when it is bought: the contract stores a hash of it, and
  the prediction itself travels encrypted to a drand round after picks close, so a sealed pick
  cannot be read from the chain while picks are open (a buyer may open its own early, or buy in
  the open). Once picks close the drand key is public and the keeper opens every ticket; a draw
  waits up to an hour past its slot for that. A ticket still sealed when its draw settles cannot
  win.
- **Ranked by distance, not drawn by chance.** Winners are the tickets whose predictions land
  closest to the feed's settled price. The game uses no random numbers, so there is no VRF.
- **Anyone can run a draw, on the feed's own price.** A draw settles on the first Chainlink round
  at or after its slot, and settling, carrying a settlement on and crediting winners are open to
  any address.
- **The treasury is paid only for draws that run.** Its 20% of each ticket is held in escrow until
  that draw has run, and goes back with the ticket if it does not.
- **Loyalty is rewarded.** Once a wallet has played 11 draws, each paid ticket it buys brings a free
  ticket in the same call, up to its usual buy (one, at one ticket a wallet), on a prediction of its
  own or the paid ticket's. Late money, arriving only for the richest draws, meets two tickets from
  every loyal wallet for its one.
  Everyone pays the same price all season. In a season of 10,000 wallets, 100 fresh wallets
  buying one ticket each into the last draw get back about $8.19 a $10 ticket at average skill;
  with no free tickets in the season they would get about $16.29 (ECONOMICS.md, "Late money").
- **An ending that pays out.** If no draw completes for 14 days, anyone may close the game: the
  open draw is refunded and what is left in the pot is shared per ticket among the draws that ran.
- **No prize lever.** No owner call sets a prize, picks a winner, changes a setting or moves
  credited money, and ownership cannot be renounced.

<!-- figures:season-10000 -->
| | Draw 1 | Draw 10 | Draw 20 | Draw 29 | Draw 30 |
|---|---:|---:|---:|---:|---:|
| Sized | $40,000 | $61,947 | $100,713 | $155,971 | $163,764 |
| T1 each (100 winners) | $144.00 | $223.01 | $362.57 | $561.50 | $655.06 |
| T2 each (300 winners) | $42.67 | $66.08 | $107.43 | $166.37 | $194.09 |
| T3 each (600 winners) | $14.67 | $22.71 | $36.93 | $57.19 | $66.72 |

10,000 wallets, one $10 ticket each, every draw: $3,000,000 a season, of which $2,400,000 (80.00%)
goes to players and $600,000 to the treasury.
<!-- /figures -->

Figures are from `sim/economics.py` at the shipped settings, not from a season that has run.
[ECONOMICS.md](ECONOMICS.md) has the tables, and the field sizes where a single draw does worse.

## How SeasonArc sizes the prize

**One dial.** Draw one is sized to a set share of the pot, the opening share: 50% as shipped, the
highest the contract accepts. A larger opening means a larger first prize and a shallower climb: at
10,000 wallets, draw one's tier-three prize is $14.67 and the closing draw is about 4.1 times draw
one, against 7.1 times at 35%, so the late draws are less rich beside the early ones and late money
gains less by skipping the start. A lower opening carries a shrinking crowd better: at 50%, a field
of 10,000 losing 5% a draw had 8 draws sized below the one before, where at 35% it had none. In our
runs the prize per paid ticket did not fall in either.

**Solved every draw.** Before any settlement, the contract solves a growth factor against the pot it
holds and the draws still to come, and sizes the draw to what that allows. The rule aims at the
direction and the ending, not an exact shape of climb. If even flat payments would run the pot dry,
it sizes the largest flat amount the pot and its future income can carry to the end.

**Fed by the reseed.** 10% of every draw but the last goes straight back into the pot, and that
share is handed to SeasonArc so the arc aims at the pot the game will actually have.

**Linked, not compiled in.** The game calls one deployed copy of SeasonArc by DELEGATECALL, and the
constructor refuses a link with no code behind it. The copy here, at
`lib/dybl-primitives/sizing/season-arc`, is SeasonArc 1.1.6, identical to `sizing/season-arc` at
commit `2b37e72` of [DYBL777/dybl-primitives](https://github.com/DYBL777/dybl-primitives) (its
`src/SeasonArc.sol` unchanged since `23c0357`), with its own
[README](lib/dybl-primitives/sizing/season-arc/README.md), tests and known issues. On Base Sepolia
the game links the copy at `0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1`, which Lettery TF links too
(SEPOLIA_TESTS.md).

## How a season plays

A ticket is $10 in USDC and carries one prediction, to the cent for ETH and to the dollar for BTC,
sealed when it is bought; one ticket per wallet per draw, and a pick cannot be changed once bought.
From 11 draws played, a wallet's paid ticket brings a free ticket with it, up to its usual buy; a
free ticket is ranked like any other, but brings no money and is not counted for the draw's size or
its number of winners. Draws are 72 hours apart and picks close 24 hours before each slot. Once
picks close, the keeper opens the sealed picks. After the slot (and once every ticket is open, or an
hour has passed), anyone settles the draw on the first feed round at or after it; the contract ranks
the opened tickets itself, stepping outward from the price through a bucket per prediction (a large
field may take more than one call). A tier left short of winners by tickets nobody opened returns
its share to the pot, or in the last draw sweeps it over every paid ticket of the season (the same
claim as the stall close). Of each ticket, 20% goes to the treasury and 80% to the pot. Of each
prize, tier one takes 36%, tier two 32%, tier three 22%, and 10% goes back to the pot; the last draw
keeps no reseed. Anyone may credit a winning ticket to its owner, who pulls it, with no deadline. A
draw with fewer than 100 tickets is refunded in full (fewer than 50 on the demo; free tickets do not
count) and reopens at the next slot; a draw in which no ticket was opened is refunded the same way.

The shipped settings are in `script/BullsSettings.sol`, read by the deploy script and the tests,
and every setting, both feeds and the beneficiary are fixed at deploy. OPERATIONS.md has the full
settings table, how winners are ranked and how ties fall, and the stall rules.

## Where Chainlink fits

SeasonArc needs no oracle, which keeps outside data out of the sizing. The game reads a Chainlink
price feed for the price each draw settles on (ETH/USD on Base, BTC/USD on Arbitrum One), checking
the feed's own answer bounds, and Chainlink's L2 sequencer uptime feed stops a settlement starting
while the network is down or has only just come back. There is no VRF and no Automation dependency:
every call a season needs is open to anyone. Neither keeper below opens sealed picks:
`script/opener` does that and runs beside either. `script/Settle.s.sol` is an optional keeper, and
[`cre/`](cre/README.md) is another: a Chainlink Runtime Environment workflow that makes those calls
on a schedule, with a fast Base Sepolia season to try it on. It is tested against mocks, it settled
and credited seasons 11 (0.4.2) and 19 (0.5.0) from Chainlink's CRE simulator, and it has not yet
run on a CRE network.

## How the code was checked

The design and the mechanisms are the author's. AI was the researcher, the economic modeller and
the co-developer: working out the maths and writing the Solidity. Each step was tested, and its
behaviour checked against the author's design, before the next began. So the tests are the evidence:

- 268 tests across 28 suites, zero failures, on forge 1.5.1: 261 run under the default profile,
  and 7 that skip there (the gas suites, run under their own profiles, and a fork suite that needs
  RPC access); 25 more for the CRE workflow (`bun test`), whose code this version did not change,
  and the opener's own check (`script/opener/test.mjs`).
- The compiled game held to its Python model to the unit through five seasons, one with tickets
  left sealed, and SeasonArc to its own model through every draw of them.
- The ranking held to a brute-force ranking of every ticket, on random fields full of ties.
- Invariant campaigns that drive random calls and 24 structured seasons, free tickets and tickets
  left sealed among them, and check the money after every step.
- Deliberate breaks to the contract and the keeper's crediting rules: 127 ways, every one caught by
  a failing test on the final code (SECURITY.md).
- Gas on the shipping settings: the heaviest call measured is 6,898,858 (GAS.md).
- A fork suite against the real feeds and USDC on each chain, run by hand: it passed on Base,
  Arbitrum One and Base Sepolia for this version.

Each claim in this README, and the test behind it, is listed in SECURITY.md, "Claims and the tests
behind them".

## Build and test

    npm install
    forge install foundry-rs/forge-std@v1.16.2
    forge test        # the whole tree needs more than 7 GB of memory to build; on less,
                      # run one file at a time: forge test --match-path test/Game.t.sol
    python3 sim/economics.py --check
    python3 tools/fragscan.py src/*.sol script/*.sol test/*.sol test/fork/*.sol test/gas/*.sol cre/contracts/*.sol cre/script/*.sol

`lib/` (apart from `lib/dybl-primitives`) and `node_modules/` are not in the tree, hence the first
two lines. The contract is 23,695 runtime bytes, 881 under the EIP-170 limit, with SeasonArc
deployed separately. Profiles, gas, the fork suite and the mutation check are in OPERATIONS.md,
"Build".

## Files

    src/BullsTF.sol            the game
    lib/dybl-primitives/...    SeasonArc 1.1.6, the sizing library it links
    script/                    the shipped settings, the deploy script and an optional keeper;
                               script/opener seals picks for buyers and opens them for the keeper
    cre/                       an optional Chainlink CRE keeper, and a fast Base Sepolia season
    test/  sim/  tools/        the suite, the model behind ECONOMICS.md, the mutation check
    .github/workflows/         the suites and checks, run on GitHub on every push to main
    play/index.html            the play page: a practice season, or the game on Base Sepolia with a wallet
                               (its Base Sepolia side buys sealed picks; its practice season still
                               plays the 0.4.2 rules)
    sim/season-lab/index.html  the Season Lab: move the settings, see a season's prizes to the cent
                               (not yet updated for 0.5.0: it still has the late price and the old rounding)
    KNOWN_ISSUES.md            carried risks and known limits: read first
    VARIANTS.md                the same game on other assets, chains and paces: crypto, gold, stocks, agents
    ECONOMICS.md               how money moves across a season, free tickets and late money
    OPERATIONS.md, GAS.md      settings, rules in full, deploying and running it, what each call costs
    SEPOLIA_TESTS.md           what was run on Base Sepolia, with every transaction findable
    CHANGELOG.md, SECURITY.md  every version that changed the code; trust, the claims and their tests

## Status

0.5.0 TESTED ON BASE SEPOLIA AND ARBITRUM SEPOLIA. NOT AUDITED, NOT ON MAINNET. A whole fast season
has run on Base Sepolia against Chainlink's live ETH/USD feed, every draw settled with
`script/Settle.s.sol`; the transactions are listed in [SEPOLIA_TESTS.md](SEPOLIA_TESTS.md). The fork
tests run the shipped settings against the live Base, Arbitrum One and Base Sepolia chains, real
USDC included. A second game was settled through the keeper's receiver, with a test wallet standing
in for Chainlink's forwarder, and then closed as stalled. Seasons 7 to 9 ran the free-ticket rules
on a copy of the contract, and season 10 ran 0.4.0 itself for 24 draws, with people playing through
the hosted play page alongside scripted wallets and agents. Seasons 11 to 16 ran 0.4.2: a $1 check
season settled from Chainlink's CRE simulator, a draw refunded and rerun, a growing crowd, a
declining crowd twice and a choppy crowd. The first declining season became the stall test: its
crowd ran out of test ETH and the game was closed as stalled. The second finished with the pot at 0,
and so did the choppy one, where each draw's total followed the crowd up and down while the prize
per paid ticket rose in every draw but one. Seasons 17 to 20 ran 0.5.0, with every pick sealed by a
drand time lock when bought and opened after picks closed: 24 draws with a draw opened from the play
page, draws with few or no tickets opened, a small field refunded, and a last draw whose unfilled
places were shared over every paid ticket of the season; then 8 draws with a quarter of the paid
tickets winning, closed as stalled; then 6 draws each settled and credited by the CRE workflow from
Chainlink's simulator; then BullsBTCtf's settings on Arbitrum Sepolia, 12 draws on BTC/USD with a
crowd rising and falling, using the same SeasonArc at the same address. In seasons 11 to 20 the
prize per winner on chain matched the Python model in every draw checked. The CRE keeper has not yet
run on a CRE network, and the code has not had a professional audit. Whether a prediction game with
prizes counts as gambling or betting under UK law, or elsewhere, has not been checked; that check
comes before any real-money use. The licence does not grant production use before 1 February 2030,
so this is published to be read, audited and run against a test network. Its limits are in
[KNOWN_ISSUES.md](KNOWN_ISSUES.md).

## Licence

Business Source License 1.1, licensor DYBL Foundation, on `src/BullsTF.sol`,
`script/Deploy.s.sol`, the play page and the Season Lab, becoming MIT on 1 February 2030. The
tests, the other scripts (the keeper's opener in `script/opener/` among them), `cre/` and the
Python under `sim/` and `tools/` are MIT already; SeasonArc, under `lib/`, carries its own
licence (as does its compiled code inside `script/SeasonArcCopy.sol`), and `test/vendor/` holds ten unmodified Chainlink
files under Chainlink's MIT licence.
Reading, auditing, testing, forking for study and building privately are all granted; a live
deployment that takes other people's money needs a separate licence. The date is there to protect
the work while it is young and unaudited, not to keep builders out. If you want to build on this,
get in touch; licence terms are part of that conversation. Full terms in [LICENSE](LICENSE).

Contact: dybl7@proton.me, or dybl777 on Discord.
