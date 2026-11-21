# Base Sepolia tests

What has been run on Base Sepolia (chain 84532), a test network, and what it showed. Every
transaction here can be opened on [sepolia.basescan.org](https://sepolia.basescan.org); the
contract pages list all of them, including each ticket buy.

Test money only: the season below used a mintable test token, not Circle's USDC (why, under
"Setup"). Real USDC is covered by the fork tests, which run the shipped settings against the live
Base, Arbitrum One and Base Sepolia chains (`test/fork/Fork.t.sol`; OPERATIONS.md, "Build").

## Season 1: a whole fast season, 18 to 19 November 2026

Built from 0.3.13 (the game's source is the same in 0.3.12 to 0.3.14) with
`cre/script/FastSeason.s.sol`: a draw every 3 hours, picks closing an hour before, a 1-unit
ticket, six draws, the smallest field 34 and up to 34 tickets a wallet, the late-entry price
2.25 times from 69% of the season. Every draw was settled and credited with `script/Settle.s.sol`;
the CRE keeper was not used.

| Contract | Address |
|---|---|
| Game | [`0xcCE03EF2fc52a1dC8b4Ef69eFA0b309AeA6F76F7`](https://sepolia.basescan.org/address/0xcCE03EF2fc52a1dC8b4Ef69eFA0b309AeA6F76F7) |
| Receiver (not used in this season) | [`0x48A359d7F6CaE5e543653bC1244c81d5A5f067e8`](https://sepolia.basescan.org/address/0x48A359d7F6CaE5e543653bC1244c81d5A5f067e8) |
| Test token (tUSDC, 6 decimals, open mint) | [`0x998ef677c12cCf007469249E2a58ceE5146A6a44`](https://sepolia.basescan.org/address/0x998ef677c12cCf007469249E2a58ceE5146A6a44) |
| SeasonArc, linked | [`0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1`](https://sepolia.basescan.org/address/0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1) |
| ETH / USD feed | [`0x4aDC67696bA383F43DD60A9e78F2C97Fbbfc7cb1`](https://sepolia.basescan.org/address/0x4aDC67696bA383F43DD60A9e78F2C97Fbbfc7cb1) |

### Setup

- SeasonArc was already on Base Sepolia at the address this build places it, and its code there
  matched this build's byte for byte (code hash `0x8e11285b4dbff25df6f5b201ef3f5ae194cf2c6bcbf9cd903db116dd7d7e89c7`,
  as OPERATIONS.md, "Checking a deployment", gives it), so the deploy linked it rather than
  placing another copy. Both games deployed in these tests link that address. SeasonArc's source
  is verified on Basescan at that address (Exact Match, 20 Nov 2026).
- The token is the script's own: Circle's test USDC allows 20 tokens per address every two hours,
  and the season needed about $580 across seven wallets. The game takes any six-decimal token
  named at deploy.
- Deploy: [token](https://sepolia.basescan.org/tx/0x0a1999cd59c0569e387d646421e5f24ba5588b23091c6be39e592d4586918e24)
  (622,168 gas), [game](https://sepolia.basescan.org/tx/0x9aeb4715a391c624486d19c59b568e3b8bcdc1a77c0ae5ada7de972ac72415bb)
  (4,224,828), [receiver](https://sepolia.basescan.org/tx/0xdb56101ecb2baee2e55dbc6b906543c1c6713c07b8f0ab344bb901a5a60492ae)
  (1,185,683), [start](https://sepolia.basescan.org/tx/0x2792607a518342fafb3c56bab16b5dcc6dcc1706325d12e36106c6aa938613a4)
  (161,359). Every setting was read back after deploying.

### Draws

| Draw | Tickets | Slot (UTC) | Settled | Settlement price | Winners, top / middle / bottom | Prize per winner | Settle | Credit |
|---|---|---|---|---|---|---|---|---|
| 1 | 34 | 18 Nov 13:58 | 14:16 | $1,788.38 | 1 / 1 / 2 | $3.43 / $3.05 / $1.05 | [503k gas](https://sepolia.basescan.org/tx/0xb68ab38d6627206a73086471458db136727365cab3557ffe9a2c085d2093faab) | [139k](https://sepolia.basescan.org/tx/0xf6ff0316bc391d8775b275e59afc3d4a96e91b27c80b61ac45eff67b649cda5d) |
| 2 | 100 | 16:58 | 17:19 | $1,747.99 | 1 / 3 / 6 | $14.27 / $4.23 / $1.45 | [439k](https://sepolia.basescan.org/tx/0xe91060fbe779a37dda43de71760191e8bb51bb33e124919ffa4cbcd7e1abf8a0) | [207k](https://sepolia.basescan.org/tx/0x3aa14f1480d497943d0650daf2f2c63738e05e50d5a41550c37ed212d97f9e69) |
| 3 | 20 | 19:58 | 20:09 | cancelled, under 34 | none | $20 refunded | [95k](https://sepolia.basescan.org/tx/0x16b74a54a55e3f42d13ac466ab8e8a5b8ec8f8a1ac5252705309ca4c6ad96ed2) | [280k](https://sepolia.basescan.org/tx/0x3c1b615af2b8141b593f03a7c96e28a41c2f76ee189b642d7688803a93ef007e) |
| 3, reopened | 40 | 22:58 | 19 Nov 05:50 | $1,755.97 | 1 / 1 / 2 | $8.70 / $7.73 / $2.66 | [418k](https://sepolia.basescan.org/tx/0xec2f66fc10698a75a337f49b723ff1c717e64e1b389d0ef2fef09694b22e1bdd) | [122k](https://sepolia.basescan.org/tx/0xdf2334d02081fd58b9fe6336f9ff01e74967d4e5809d821c7a7c9dbe2bc770ff) |
| 4 | 150 | 07:58 | 09:27 | $1,802.03 | 2 / 4 / 9 | $20.99 / $9.33 / $2.85 | [449k](https://sepolia.basescan.org/tx/0x2309823cfb094669ac7c63a05b3caf8195297e89ab9e4612c82b2d19bba3f022) | [261k](https://sepolia.basescan.org/tx/0xc0bfa38c720833157abb64b17b489b2672730176a3d4439aa5a9d41ee815ffa2) |
| 5 | 60 | 13:58 | 14:12 | $1,814.38 | 1 / 2 / 3 | $28.89 / $12.84 / $5.88 | [396k](https://sepolia.basescan.org/tx/0x93e74ac6be9380301ddb1e201123a628240152b41554e6746075c581728a857b) | [150k](https://sepolia.basescan.org/tx/0xf775fd4e41ad129a0a37517d459ba9ac153f229132b6a69e6c6dfd3827f871cb) |
| 6, last | 100 | 16:58 | 17:03 | $1,764.84 | 1 / 3 / 6 | $81.21 / $24.06 / $8.27 | [401k](https://sepolia.basescan.org/tx/0x51644cc87dd1e6f064695593d5cebb0ab3c5711f0fbbb53e35cfce2991dec9b9) | [207k](https://sepolia.basescan.org/tx/0xf8cbab68dd6a4a46f02a8fd1019d7f340cb602db5f8986b69d848bdbc11ee27c) |

Each draw settled in one call; no draw needed `continueSettle`. The ticket buys sampled cost
238,000 to 302,000 gas, the first in a draw the most (GAS.md gives the cases).

### What it showed

- **A draw under the minimum field** was cancelled at settlement, every ticket refunded in full,
  and the same draw number reopened at the next slot ([the cancel](https://sepolia.basescan.org/tx/0x16b74a54a55e3f42d13ac466ab8e8a5b8ec8f8a1ac5252705309ca4c6ad96ed2)).
- **Late settlement.** The reopened draw 3 was settled 6 hours 52 minutes after its slot, and draw 4
  1 hour 29 minutes after its slot. Each time the next draw moved to the first slot that still left
  the full hour of buying (07:58, then 13:58), as OPERATIONS.md describes.
- **Settling waits for the feed.** The Base Sepolia ETH / USD feed published its first round after
  the slot 4 to 13 minutes later in the draws timed (14:11 for 13:58, 17:02 for 16:58); the
  keeper script reported "no round at or after the slot yet" until then, and the draw settled on
  that first round.
- **The late-entry price** was charged on 59 tickets (from draw 5, wallets with two draws or fewer:
  [a late ticket](https://sepolia.basescan.org/tx/0x7f63067d4832203df1922b2eadfb7943639c47c6473e41615ff8e2a9ad2f1947)),
  and not to the wallet that had played four draws.
- **The books.** After every draw the token the game held equalled what it owed (`solvency()`), and
  prizes owed returned to zero after crediting.
- **The season end.** After the last draw the game was ENDED with an empty pot. 504 tickets were
  bought (445 at 1 unit, 59 at 2.25), $577.75 in all; the 20 in the cancelled draw were refunded,
  leaving $557.75 in play: $111.55 (20%) to the treasury and $446.20 (80%) back to players as
  prizes, with $0.000004 of rounding left for the beneficiary. Every wallet with a balance claimed
  ([one claim](https://sepolia.basescan.org/tx/0xda9a0a96790d26e64215b9f09aa52e4de503f100e62a9b46636d27f9a3563b72),
  64,184 gas), the owner withdrew the treasury ([44,543](https://sepolia.basescan.org/tx/0x3d80d7ba32f117fb84073051736c23209fff901a0c3dc4c439523a1318f9b486))
  and the rounding went to the beneficiary ([56,064](https://sepolia.basescan.org/tx/0xa77c7a355c16bcec293be050ccc30951c58ee69d083c1d5b7e887210547dc860)),
  leaving the game holding nothing.
- **Clustered test predictions.** Each test wallet's predictions sat a cent apart near the price at
  buying time; when ETH then moved about $40, the wallet nearest the new price took every prize in
  draws 2 and 6. That is how the test picked its numbers, not a property of the game.

### Snags met, for anyone repeating this

- The signing wallet was an EIP-7702 smart account, which Base Sepolia allows one pending
  transaction at a time ("in-flight transaction limit reached for delegated accounts"). Sending
  each transaction after the one before is mined (`--slow` for forge) avoided it.
- The public RPC, `sepolia.base.org`, sometimes reported out-of-date nonces ("nonce too low",
  "replacement transaction underpriced") and limits `eth_getLogs` to 200 blocks. Waiting for each
  receipt and reading state again before resending avoided the first; the transaction lists here
  were read from `base-sepolia-rpc.publicnode.com`, which allows 50,000 blocks with an address
  filter.

## Season 2: the keeper's receiver and a stalled game, 20 to 21 November 2026

A second game from the same build and `FastSeason.s.sol` (four draws), with its receiver's forwarder
set to the test wallet, so that wallet could send the receiver exactly the reports Chainlink's
forwarder would (`onReport`, the report `abi.encode(chainId, action, arg)`, the action read from the
receiver's `nextAction()`). Draw 1 was settled and credited through the receiver; draw 2 was then left
unsettled until the game could be closed as stalled.

| Contract | Address |
|---|---|
| Game | [`0xd10FFd586deD5f06D012761Bb3983D3348B17158`](https://sepolia.basescan.org/address/0xd10FFd586deD5f06D012761Bb3983D3348B17158) |
| Receiver | [`0x6e6626854c41bF36188663Da026b98e9cA70bEd1`](https://sepolia.basescan.org/address/0x6e6626854c41bF36188663Da026b98e9cA70bEd1) |

Deploy: [game](https://sepolia.basescan.org/tx/0x4c803b81edc263d5802a3b316c5485bcf0b66306dd96a65cc8d8f0c9505cdc63) (4,224,828 gas),
[receiver](https://sepolia.basescan.org/tx/0xc65cd0e20b729e173af41fb33154eab8997cd8a88d9c8a4909700317126c6cf5) (1,185,683),
[start](https://sepolia.basescan.org/tx/0xf1997ac4ce2cc8aded8b8a98eb87a75a049b60b0dff5b49613c5613d235c04ab) (161,347); it links the
same SeasonArc and reuses season 1's test token.

| Step | Result | Gas |
|---|---|---|
| A SETTLE report naming the round before the right one | [reverted](https://sepolia.basescan.org/tx/0xd04f1154908dd6e75a2d93dd24fbf652a3f7d82ac42913545fbe1d71b9d14615) with the game's `BadRound`; nothing changed | 85,725 |
| The SETTLE report with the right round | [draw 1 settled](https://sepolia.basescan.org/tx/0x7690d824966f5c62ca9da63aced4bbc43bcc942d6375c2d8a969986400d83ccb) at $1,745.53: 1 / 1 / 2 winners | 517,224 |
| A CREDIT report | [all 34 tickets looked at](https://sepolia.basescan.org/tx/0x809aa6c738f5a795587e1f63078c9c018b2bf35972a2efcf8bf869c40ab8f3e1), the 4 winners credited; `nextAction()` then reported nothing to do | 623,769 |
| Draw 2: 40 tickets, slot 20 Nov 14:34 UTC, left unsettled | `closeStalledGame` allowed from 21 Nov 04:34 (14 hours after the slot, as a draw holding the minimum field requires) | |
| `closeStalledGame` | [the game ENDED](https://sepolia.basescan.org/tx/0x63852d58a5a7bd1561f68b5888550ac681c033ead8ae7c5160cada0a01d49759); draw 2's $40 refunded; the $18.632 left in the pot shared at $0.548 a ticket over the 34 tickets of the draw that resolved, nothing left over for the beneficiary | 135,084 |
| A CREDIT report after the close | [the 40 refunds credited](https://sepolia.basescan.org/tx/0x50ba77bac36ea2cc4efd595a47d22a1297b0d0840166a44726fce29023103ef3) | 771,603 |
| Claims | [prizes and refund](https://sepolia.basescan.org/tx/0xd60b4b141a02f933ca73b8a4d540b20623b4d25eb7f7cd7338f73955f3f0aec6) (47,084), [sweep share](https://sepolia.basescan.org/tx/0x7a4137912b41d11901ee8d3fd49217a8ff08b721c04c34f6847801080b4f7583) (52,329), [the second wallet's refund](https://sepolia.basescan.org/tx/0x98cc242f007b6069eec33b9621cc20906bb21f0b5e5d929d3f44ea85e6f93bdc) (43,748), [the treasury](https://sepolia.basescan.org/tx/0x7e251e1a0c0f1bc4e5e80586966188e1e3458a4d5bf79a76c83943f6a4764f16) (41,705) | |
| Refused, as designed | a second `claimSweep` from the same wallet (`AlreadyClaimed`); `claimSweep` from a wallet whose only tickets were refunded (`NothingToClaim`); `claimResidue` with nothing left over (`NothingToClaim`) | |

After the claims the game held nothing. Every report was well under CRE's 10,000,000 gas a
transaction. The CRE workflow itself did not send these: the receiver, the game and the report format
were exercised, Chainlink's forwarder and DON were not.

## Mainnet deploy rehearsal, 20 November 2026

The deploy script was run without broadcasting against all three chains. Before 0.3.14 it stopped
on Base mainnet with `NotActivated`: Base's ETH / USD feed code uses instructions newer than the
paris build setting, which forge's local EVM refused. From 0.3.14 the script makes those reads
through the node, and the rehearsal completed on Base (about 5.96 million gas, SeasonArc
included), Arbitrum One (about 5.95 million) and Base Sepolia (about 5.49 million, SeasonArc already
placed). Nothing was deployed. The keeper script needs `--evm-version cancun` for the same reason
(OPERATIONS.md, "Each draw").
