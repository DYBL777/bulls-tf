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
| BullsTF | 18,726 | 5,850 |
| SeasonArc (linked library) | 1,310 | 23,266 |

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
| 100 | sd $50 | 1 | 569,924 |
| 100 | sd $50, through a proxy | 1 | 578,315 |
| 1,000 | sd $50 | 1 | 985,633 |
| 10,000 | sd $50 | 2 | 3,455,018 |
| 111,111 | sd $50 | 3 | 3,419,970 |
| 111,111 | sd $200 | 8 | 3,415,546 |
| 111,111 | every ticket on its own cent | 19 | 3,373,636 |
| 100 | 95 tickets parked at the ceiling | 2 | 6,790,753 |

The 10,000-ticket case measured both ways, isolated and cold-marked, gives 3,455,018 and
3,421,083 for the heaviest call, so the field-cap figures from the cold-marked method stand
within about 1% of what separate transactions would show. After each field-cap settlement the test
also reads every ticket's tier back against the winner counts and checks the books, outside the
measured calls.

The work follows the distinct predictions inside the winning band, not the tickets sold. The
heaviest case per ticket is a crowd that has spread itself thin: 111,111 tickets each on its own
cent puts 11,112 distinct predictions in the winning band, and takes 19 calls. The heaviest single
call is the field parked at the ceiling, where most units are scans across empty range, each
reading two storage words. Every call stays under 7 million gas, well inside a block on Base or
Arbitrum One.

## Rerunning

    FOUNDRY_PROFILE=gas forge test -vv
    FOUNDRY_PROFILE=gaslarge forge test -vv
