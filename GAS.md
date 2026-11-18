# Gas

Measured on the shipping compiler settings (solc 0.8.24, viaIR, optimizer 1 run, paris), by
`test/gas/Gas.t.sol` (every call its own transaction) and `test/gas/GasLarge.t.sol` (the field
cap, in one transaction with the game's storage marked cold before each measured call). Figures
are execution gas for the call; a transaction adds 21,000 and its calldata.

Crowd shapes are assumptions: predictions spread roughly normally around the settled price with
the stated standard deviation, or every ticket on its own cent.

## Size

| Contract | Runtime bytes | Under the 24,576 limit |
|---|---:|---:|
| BullsTF | 18,930 | 5,646 |
| SeasonArc (linked library) | 1,310 | 23,266 |

SeasonArc's 1,310 is the build the deploy script accepts and deploys. One earlier build of the
whole tree reported 1,464 for the same source, as solc's output can depend on what else is in the
compile; a full build from a wiped tree gives 1,310 (OPERATIONS "Deploy").

## Buying and claiming

| Call | Gas |
|---|---:|
| `buyTicket`, the first ticket in a new stretch of 256 predictions | 299,914 |
| `buyTicket`, a new prediction in an occupied stretch | 175,043 |
| `buyTicket`, a prediction someone already holds | 155,143 |
| `settleTickets`, 1 ticket | 47,412 |
| `settleTickets`, 100 tickets | 1,692,180 |
| `claimPrize` | 62,251 |

A first buy costs most because it writes a new player record and new bitmap words.

## Settling

`settleDraw` reads the round, sizes the draw and starts the walk; `continueSettle` carries it on.
Each call spends at most `WALK_BUDGET` (1,200) work units: a scan step or a ranked bucket each.
Except where marked, the test feed is read directly, not through a proxy: the answer-bounds reads
go to the feed itself and fail. The row marked "through a proxy" puts the feed behind a proxy
stand-in whose aggregator reports bounds (the shipped feed addresses are proxies), so each round
read takes the extra hop and the bounds come from a second contract.

| Field | Crowd | Calls | Heaviest call |
|---:|---|---:|---:|
| 100 | sd $50 | 1 | 579,881 |
| 100 | sd $50, through a proxy | 1 | 588,951 |
| 1,000 | sd $50 | 1 | 995,590 |
| 10,000 | sd $50 | 2 | 3,464,975 |
| 111,111 | sd $50 | 3 | 3,429,927 |
| 111,111 | sd $200 | 8 | 3,425,503 |
| 111,111 | every ticket on its own cent | 19 | 3,383,593 |
| 100 | 95 tickets parked at the ceiling | 2 | 6,800,710 |
| 250,000 | sd $50 | 3 | 3,429,935 |
| 500,000 | sd $50 | 3 | 3,429,935 |
| 555,555 | every ticket on its own cent | 93 | 3,383,601 |
| 1,111,110 | sd $50 | 3 | 3,429,935 |
| 1,111,110 | sd $200 | 9 | 3,428,668 |

The 10,000-ticket case measured both ways, isolated and cold-marked, gives 3,464,975 and
3,431,040 for the heaviest call, so the field-cap figures from the cold-marked method stand
within about 1% of what separate transactions would show. After each field-cap settlement the test
also reads every ticket's tier back against the winner counts and checks the books, outside the
measured calls.

The rows from 250,000 up are `test/gas/BigField.t.sol`: the shipped ETH settings with the cap raised
to the contract's ceiling of 1,111,110, the same cold-marked method, and the prizes owed checked
against the winner counts after each draw. A bigger field needs more calls, not bigger ones. A field
of 1,111,110 each on its own cent did not complete on a test machine with 7 GB of memory; from the
555,555 row it would take about 186 calls. OPERATIONS, "Choosing a field cap", turns the calls into
time at the keeper's schedule.

The work follows the distinct predictions inside the winning band, not the tickets sold. The
heaviest case per ticket is a crowd that has spread itself thin: 111,111 tickets each on its own
cent puts 11,112 distinct predictions in the winning band, and takes 19 calls. The heaviest single
call is the field parked at the ceiling, where most units are scans across empty range, each
reading two storage words. Every call stays under 7 million gas, well inside a block on Base or
Arbitrum One.

## Rerunning

    FOUNDRY_PROFILE=gas forge test -vv
    FOUNDRY_PROFILE=gaslarge forge test -vv
    BIG_FIELD=true FOUNDRY_PROFILE=gaslarge forge test --match-path test/gas/BigField.t.sol --threads 1 -vv
