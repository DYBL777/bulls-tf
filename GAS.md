# Gas

Measured on the shipping compiler settings (solc 0.8.24, viaIR, optimizer 1 run, paris), by
`test/gas/Gas.t.sol` (every call its own transaction) and `test/gas/GasLarge.t.sol` (the field
cap, in one transaction with the game's storage marked cold before each measured call). Figures
are execution gas for the call; a transaction adds 21,000 and its calldata.

Crowd shapes are assumptions: predictions spread roughly normally around the settled price with
the stated standard deviation, or every ticket on its own cent. A buy carries a 642-byte stand-in
for its drand-locked pick; a lock made by `script/opener/lock.mjs` is 641 bytes. A buy that brings
a free ticket on the same seal records the lock twice.

## Size

| Contract | Runtime bytes | Under the 24,576 limit |
|---|---:|---:|
| BullsTF | 23,695 | 881 |
| SeasonArc (linked library) | 1,310 | 23,266 |

SeasonArc's 1,310 is the recorded copy the deploy and the tests place (`script/SeasonArcCopy.sol`).
This tree compiles the same source to 1,464 bytes, as solc's output can depend on what else is in
the compile; the compiled copy is not deployed (OPERATIONS "Deploy").

## Buying, opening and claiming

| Call | Gas |
|---|---:|
| `buyTicket`, sealed, the draw's first ticket | 272,710 |
| `buyTicket`, sealed, a later ticket | 187,222 |
| `buyTicket`, sealed, a wallet's first buy in draw 12 | 223,608 |
| `buyTicket`, sealed, with its free ticket sealed apart (draw 12) | 265,766 |
| `buyTicket`, sealed, with its free ticket on the same seal (draw 12) | 254,919 |
| `reveal`, 1 ticket, the first in a new stretch of 256 predictions | 138,145 |
| `reveal`, 1 ticket, a new prediction in an occupied stretch | 81,674 |
| `reveal`, 1 ticket, on a prediction already open | 61,774 |
| `reveal`, 100 tickets in one call, sd $50 | 5,070,226 |
| `settleTickets`, 1 ticket | 47,828 |
| `settleTickets`, 100 tickets | 1,542,752 |
| `claimPrize` | 62,268 |

A draw's first buy costs most because it writes new records for the draw. Opening a pick is where
a ticket is filed into its bucket, so the first pick in a new stretch of predictions costs most.

**Opening a draw's picks.** In a batch of 100, opening cost about 50,700 gas a ticket. At that
rate a draw of 10,000 tickets takes about 507 million gas to open and one of 111,111 about 5.6
billion, all of it between picks closing and the opening wait running out (`PICK_CUTOFF +
REVEAL_GRACE`, 25 hours as shipped, 30 minutes on the hourly pace) if every ticket is to be able
to win. A CRE transaction may use 10 million gas, about 190 tickets at this rate, so at
one report every 3 minutes a 10,000-ticket draw would take about 53 reports (2.6 hours) and a
111,111-ticket draw about 585 (29 hours); the CRE workflow does not open picks for that reason.
`script/opener/open.mjs` opens them in batches of 100, one transaction each (KNOWN_ISSUES 23 and
26).

## Settling

`settleDraw` reads the round, sizes the draw and starts the walk; `continueSettle` carries it on.
Each call spends at most `WALK_BUDGET` (1,200) work units: a walk step or a ranked bucket is one,
and each word of the ticket scan (eight tickets) is four. Except where marked, the test feed is
read directly, not through a proxy: the answer-bounds reads go to the feed itself and fail. The row
marked "through a proxy" puts the feed behind a proxy stand-in whose aggregator reports bounds (the
shipped feed addresses are proxies), so each round read takes the extra hop and the bounds come
from a second contract.

| Field | Crowd | Calls | Heaviest call |
|---:|---|---:|---:|
| 100 | sd $50 | 1 | 708,369 |
| 100 | sd $50, through a proxy | 1 | 717,440 |
| 1,000 | sd $50 | 1 | 1,797,598 |
| 10,000 | sd $50 | 6 | 3,561,417 |
| 111,111 | sd $50 | 49 | 3,541,282 |
| 111,111 | sd $200 | 40 | 3,541,282 |
| 111,111 | every ticket on its own cent | 44 | 3,540,913 |
| 100 | 95 tickets parked at the ceiling | 2 | 6,898,858 |

With winners at a quarter of the field, the most the constructor allows (KNOWN_ISSUES 28), the same
field-cap cases (`GasLargeQuarterTest`) take more calls at the same heaviest call:

| Field | Crowd | Calls | Heaviest call |
|---:|---|---:|---:|
| 10,000 | sd $50 | 8 | 3,540,913 |
| 111,111 | sd $50 | 52 | 3,541,282 |
| 111,111 | sd $200 | 54 | 3,541,282 |
| 111,111 | every ticket on its own cent | 76 | 3,540,913 |

The 10,000-ticket case measured both ways, isolated and cold-marked, gave 3,561,417 and 3,540,913
for the heaviest call, so the field-cap figures from the cold-marked method stand within about 1%
of what separate transactions would show. After each field-cap settlement the test also reads
every ticket's tier back against the winner counts and checks the books, outside the measured
calls.

The walk's work follows the distinct predictions inside the winning band, not the tickets sold.
Since picks are sealed, every settlement also scans the draw's ticket ids to find each tier line's
last winner, at four units for every eight tickets up to that winner, so the number of calls now
grows with the field: 6 for 10,000 tickets where 0.4.2 took 2, and 40 to 49 for 111,111 where it
took 3 to 19. The heaviest single call is the field parked at the ceiling, where most units are
scans across empty range, each reading two storage words. Every call measured stays under 7
million gas, well inside a block on Base or Arbitrum One.

`test/gas/BigField.t.sol` settles fields past the shipped cap, up to the contract's ceiling of
1,111,110 tickets. It was last run before free tickets and sealed picks, when the heaviest call was
3,429,935 and the fields took 3 to 9 calls (93 for 555,555 tickets each on its own cent). It has
not been run on this version. The scan alone would take about 210 calls at 500,000 tickets and
about 463 at 1,111,110 (four units for every eight tickets, 1,200 a call); OPERATIONS, "Choosing a
field cap", treats those as estimates.

## Rerunning

    FOUNDRY_PROFILE=gas forge test -vv
    FOUNDRY_PROFILE=gaslarge forge test -vv
    BIG_FIELD=true FOUNDRY_PROFILE=gaslarge forge test --match-path test/gas/BigField.t.sol --threads 1 -vv
