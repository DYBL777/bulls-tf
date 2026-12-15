# Running a season with Chainlink CRE

BullsTF needs no keeper contract and no Automation upkeep: settling a draw, carrying a settlement
on and crediting winners are open to any address. This folder is an optional way to have a
[Chainlink Runtime Environment](https://docs.chain.link/cre) (CRE) workflow make those calls on a
schedule, and a fast Base Sepolia season to try it with.

Status: the receiver, the workflow and the fast season are tested against mocks (Foundry, and
`bun test` on the CRE SDK's test runtime), and the receiver behind Chainlink's own forwarder
contract with test signers. The workflow has run two seasons in Chainlink's CRE simulator with real
transactions on Base Sepolia (seasons 11 and 19 in [SEPOLIA_TESTS.md](../SEPOLIA_TESTS.md): on
0.4.2, six settle reports and five credit reports; on 0.5.0, six of each). It has not been deployed to a CRE network, and nothing here has
been audited.

## How it fits

    CRE cron  ->  workflow reads nextAction()  ->  signed report  ->  Chainlink forwarder
                                                                          |
                    BullsTF  <-  settleDraw / continueSettle / settleTickets  <-  BullsKeeperReceiver

A workflow cannot call a contract's functions directly. It sends a signed report to Chainlink's
forwarder, which hands it to a receiver contract's `onReport`. `BullsKeeperReceiver` is that
receiver for one game. It holds no funds and has no say in a prize, a winner or a setting; it
makes calls any address could make.

- **The receiver decides what is due** (`nextAction`), so the workflow holds no game rules beyond
  finding a feed round. Settling and carrying a settlement on come first, then crediting. The
  same read gives the game's and its feed's addresses (both fixed for the game's life), so the
  workflow spends no reads of its own on them.
- **The workflow finds the round.** The game settles only on the first round at or after the
  draw's slot. The workflow starts at the feed's latest round, doubles its way back to one that
  predates the slot, and bisects: 12 chain reads at most, and 14 with the trial run and the
  credit check below, inside CRE's 15 per run
  ([Service Quotas](https://docs.chain.link/cre/service-quotas)). It reaches a round up to 31
  back. A slot further back than that (a keeper that was down for hours) is settled by hand with
  `script/Settle.s.sol`. While the workflow cannot name a round (the feed has not published since
  the slot, or the slot is out of reach), it sends a credit report instead when earlier winners
  are due (`creditDue`).
- **The workflow tries the settle before sending it.** A draw whose round the game refuses (a
  round at the feed's bounds, the sequencer down) can stay unsettleable until the stall close.
  Each run first makes the `settleDraw` call as a read, which changes nothing. If the game
  refuses it, the run credits earlier winners instead when any are due, and otherwise sends
  nothing, so a stuck draw does not cost a failed transaction every run. Only a failure that says
  the call reverted counts as a refusal. Anything else (out of gas, since the trial's gas comes
  from the node that answers it and CRE documents no gas limit for reads; a node error; wording
  not seen before) sends the settle with its own gas limit, so an unexpected message costs at
  most a failed transaction rather than leaving the draw waiting. The trial's full message is
  logged.
- **A settle refused on chain credits instead.** The state can change between the trial and the
  transaction. The receiver then uses the report to credit earlier winners, and logs
  `SettleRefused`; with nothing to credit, the report reverts. The workflow's own log still says
  it sent a settle. A failure with no reason (out of gas, say) is not taken for a refusal: the
  report reverts, and the next run tries again.
- **One job per run.** Each cron run sends at most one report. At a three-minute schedule a
  small field settles and credits within minutes. Crediting looks at 100 tickets per report, so
  a field near the 111,111 cap needs about 1,100 credit reports a draw: shorten the schedule (CRE
  allows 30 seconds) or credit in batches yourself (`script/Settle.s.sol credit`). A CRE
  transaction may use 10 million gas ([Service Quotas](https://docs.chain.link/cre/service-quotas)); the workflow sends 8 million for
  a settle or a carry-on and 6 million for a credit. A run may take up to five minutes, so two
  runs can overlap; the later report is then out of turn, reverts, and shows only as an error in
  the workflow log. When the network's reply leaves out the receiver's outcome, the log says so
  rather than reporting the job done.
- **Reads use the latest block.** Finalized blocks on Base trail the latest by several minutes, so
  `nextAction` read there would name jobs already done.
- **It does not open sealed picks.** Since 0.5.0 a pick is sealed when it is bought and has to be
  opened with `reveal` once picks close, using the drand key for the round it was locked to. The
  workflow and the receiver do not do this; `script/opener/open.mjs` does, and runs alongside the
  workflow. Without it, a draw waits an hour as shipped (20 minutes on the fast test season) past
  its slot and is then cancelled if no buyer opened a ticket, or runs on the tickets that were
  opened, the rest losing (KNOWN_ISSUES 23 and 26).

## Files

    contracts/BullsKeeperReceiver.sol   the receiver
    contracts/TestUSDC.sol              a six-decimal test token anyone can mint (test networks only)
    script/FastSeason.s.sol             deploy, start and play a fast season on Base Sepolia
    workflow/                           the CRE workflow (TypeScript) and its tests
    project.yaml, env.example           CRE project settings and the key file to copy to .env

Tests: `test/Receiver.t.sol` (the receiver against a real game and a pretend forwarder, including
a whole 30-draw season on reports alone), `test/FastSeason.t.sol` (the fast settings and the
three script steps), `test/Forwarder.t.sol` (the receiver behind Chainlink's KeystoneForwarder:
signed reports, the real metadata, the ERC-165 check it makes, and the worst credit report at
4.3 million gas with storage cold, inside the workflow's 6 million credit limit) and
`workflow/workflow.test.ts`.

## Test it in stages

1. **Foundry.** `forge test --match-path "test/{Receiver,FastSeason}.t.sol"`.
   No account, no network.
2. **CRE simulator, dry run.** Needs a CRE account and `cre login`; no deploy approval. From this
   folder, after `cd workflow && bun install`, copying `env.example` to `.env`, and putting the
   deployed receiver's address in `workflow/config.staging.json` (the shipped zero placeholder
   is refused, so the workflow does not start without it):
   `cre workflow simulate workflow --target staging-settings`. A cron trigger runs once, at
   once, against the chain in `project.yaml`; writes are not sent. Two things to confirm on the
   first runs, which the tests check only against mocks: how a refused trial settle is worded in
   the log (the workflow counts it as a refusal only when the message says the call reverted),
   and whether the reply to a sent report includes the receiver's outcome (when it does not, the
   log says so). Seasons 11 and 19 answered the second: all 23 replies included the receiver's
   outcome. The first is still open, because no draw was refused in either season (in season 19
   the workflow waited for a feed round rather than sending a settle the game would refuse).
3. **CRE simulator, real transactions.** The same command with `--broadcast`. Reports go through
   Chainlink's mock forwarder, and the account needs Base Sepolia ETH. One run does one job, so
   something has to run it every few minutes.
4. **Deployed workflow.** `cre workflow deploy workflow --target staging-settings` runs the
   workflow on Chainlink's network on its own schedule. Deploying needs approval for your
   organisation (`cre account access`); simulating does not. The settings use the private
   registry, which needs no wallet or gas. Before the workflow runs unattended, call
   `setExpectedWorkflowId` on the receiver with the deployed workflow's ID: Chainlink strongly
   recommends a workflow ID check in production, and with both pins unset any workflow on the
   shared forwarder can send reports to the receiver. The ID changes whenever the workflow's code
   or config changes, so set it again after every redeploy.

Chainlink's simulator and its deployed network use different forwarder addresses on Base Sepolia
(the [Forwarder Directory](https://docs.chain.link/cre/guides/workflow/using-evm-client/forwarder-directory-go)
lists both). Deploy the receiver with the simulator's forwarder for stages 2 and 3, then move it
to the deployed one with `setForwarder`. The simulator's forwarder sends no workflow metadata, so
leave `setExpectedWorkflowOwner` and `setExpectedWorkflowId` unset until stage 4.

## A fast season on Base Sepolia

`script/FastSeason.s.sol` runs the demo on a clock 24 times faster than the shipped one: a draw
every 3 hours, picks closing an hour before, six draws (about 18 hours; set `TOTAL_DRAWS` for
another length, 4 to 156). The ticket is 1 test USDC, the smallest field is 34 and one wallet may
hold 34 tickets, so one wallet can fill a draw. Circle's test USDC is limited to 20 per address
every two hours, so the script deploys its own mintable token.

    # 1. Deploy the token, the game and the receiver (set BENEFICIARY and FORWARDER first)
    forge script cre/script/FastSeason.s.sol:FastSeason --sig "deploy()" \
        --rpc-url $BASE_SEPOLIA_RPC_URL --account <keystore> --broadcast

    # 2. Open the first draw, 3 hours ahead (GAME is the address deploy printed)
    GAME=0x... forge script cre/script/FastSeason.s.sol:FastSeason --sig "start()" \
        --rpc-url $BASE_SEPOLIA_RPC_URL --account <keystore> --broadcast

    # 3. Each draw, buy the field: run this again after every draw
    GAME=0x... TEST_USDC=0x... forge script cre/script/FastSeason.s.sol:FastSeason --sig "play()" \
        --rpc-url $BASE_SEPOLIA_RPC_URL --account <keystore> --broadcast

`play()` tops up to `TICKETS` (default 34) and does nothing once picks have closed, so it is safe
to run on a timer. Add `--slow` when the signer is an EIP-7702 smart account (OPERATIONS.md,
"Deploy"). SEPOLIA_TESTS.md records a whole season run this way. `play()` buys
sealed and opens its own tickets at once, the free tickets that come with its buys included, so
the season does not need a keeper to open picks.
`play/index.html` buys sealed tickets on a 0.5.0 game, and `script/opener/lock.mjs` makes a seal
and lock for a buy by hand. Picks are open from
a draw's settlement until an hour before the next slot.

The ETH/USD feed on Base Sepolia updates when it chooses to, not on a clock. The game settles on
the first round at or after a slot, so a feed that updates rarely makes a 3-hour draw settle
late. Read the feed's round times before relying on the 3-hour clock.

## Trust

- Only `forwarder` may call `onReport`. The owner can change it, never to zero, and can pin the
  workflow's owner and ID once deployed (set the ID before the workflow runs unattended);
  ownership moves in two steps and cannot be renounced.
- A report carries the chain id and is refused on another chain. There is no replay guard: a
  repeated report, including one that failed and is sent again later, repeats a call that anyone
  could make, and the game refuses it out of turn. Chainlink's guide
  ([Writing Data Onchain](https://docs.chain.link/cre/guides/workflow/using-evm-client/onchain-write/writing-data-onchain))
  suggests putting the target chain and the cron's scheduled time in each report against
  replays; the time is left out here on purpose, for that reason.
- A report does not name its receiver, and the forwarder's signatures cover the report but not
  the receiver it is delivered to. A report from this workflow could be delivered to another
  receiver that reads the same format; each call it makes there is still one any address could
  make. The workflow ID pin refuses reports from other workflows. A workflow that drives more
  than one game should put the receiver's address in its reports.
- A credit the cursor has not reached can still be credited by anyone through `settleTickets`.
- The receiver and workflow add a dependency on Chainlink's forwarder and on the workflow's
  availability. If either stops, the same calls can be made by hand or by any address, and a game
  nobody settles can be closed after its stall timeout, as before.
