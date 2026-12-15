# Sepolia tests

What has been run on Base Sepolia (chain 84532) and, for season 20, Arbitrum Sepolia (chain
421614), both test networks, and what it showed. Every transaction here can be opened on
[sepolia.basescan.org](https://sepolia.basescan.org), or for season 20 on
[sepolia.arbiscan.io](https://sepolia.arbiscan.io); the contract pages list all of them, including
each ticket buy.

Test money only: seasons 1 to 3 used a mintable test token, not Circle's USDC (why, under
season 1's "Setup"); seasons 4 to 10 and 12 to 16 used Circle's test USDC, and seasons 11 and 17 to 20 a separate test token (tUSDC) that anyone may mint. Real USDC is covered by the fork tests, which run the shipped settings against the live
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

## Season 3: the hourly variant with a growing field, 21 to 22 November 2026

The hourly variant (`BullsETHtf-1h` in `script/BullsSettings.sol`: a draw every hour, picks closing
20 minutes before, a 1-unit ticket, up to 10 tickets a wallet) with test overrides: 24 draws, the
smallest field 34, the test token from season 1, no sequencer feed. The late-entry price was 2.25
times from draw 17 (69% of the season) for wallets that had played under 34.5% of the draws so far.
Every draw was settled and credited through the receiver, with the test wallet set as its forwarder
as in season 2.

Fifteen test wallets bought tickets by scripted rules (copying the price, spreading around it,
following the trend, round numbers, anchoring on the last result, copying other wallets, filling the
widest gaps late, and others), joining at different draws so the field grew from about 36 tickets to
99. One human player bought through the play page.

| Contract | Address |
|---|---|
| Game | [`0x8D8661B8D79B2f3965A442705a92E4b48568F245`](https://sepolia.basescan.org/address/0x8D8661B8D79B2f3965A442705a92E4b48568F245) |
| Receiver | [`0xD90c67045836B73536cdAadF578F5cEb2e29B976`](https://sepolia.basescan.org/address/0xD90c67045836B73536cdAadF578F5cEb2e29B976) |

Deploy: [game](https://sepolia.basescan.org/tx/0xb93c294ff5f41e66099c882bcbe749e0d75303784130a86414f05edcb53d325f)
(4,224,828 gas), [receiver](https://sepolia.basescan.org/tx/0x8de826f9ae37939775c4ad68650d1e927a9a498a04b169ce09ca0565c70342c0)
(1,185,683). It links the same SeasonArc and reuses season 1's test token.

### Draws

Times are UTC. The settle link is the receiver's SETTLE report (the game's settlement plus the
receiver's own work).

| Draw | Tickets | Slot | Settled | Settlement price | Winners, top / middle / bottom | Prize per winner | Settle |
|---|---|---|---|---|---|---|---|
| 1 | 37 | 21 Nov 13:00 | 13:18 | $1,663.20 | 1 / 1 / 2 | $3.73 / $3.32 / $1.14 | [537k gas](https://sepolia.basescan.org/tx/0x84ed26561b2c6711023c25760c99515cc13b01d0ffcb1a1a1b597bfdf1a47673) |
| 2 | 36 | 14:00 | 14:04 | $1,699.10 | 1 / 1 / 2 | $3.95 / $3.51 / $1.21 | [555k gas](https://sepolia.basescan.org/tx/0xc3f6a6ad72146a2788b126f0447fa3a97c2c8f2d07951c72c4ae9a2dd36f1aed) |
| 3 | 35 | 15:00 | 15:05 | $1,690.20 | 1 / 1 / 2 | $4.18 / $3.72 / $1.28 | [550k gas](https://sepolia.basescan.org/tx/0x03eb244bd15a34fe9accc4778fc1a72d3a5bf5cb2e5ad3358eaef920acb87975) |
| 4 | 40 | 16:00 | 16:06 | $1,676.92 | 1 / 1 / 2 | $5.20 / $4.62 / $1.59 | [542k gas](https://sepolia.basescan.org/tx/0x5b1401e3983b4d0fea25668a69e97763d449f56bbfe2c659d1af606e2b686962) |
| 5 | 1 | 17:00 | 17:04 | cancelled, under 34 | none | $1 refunded | [109k](https://sepolia.basescan.org/tx/0x3314ec5cdc07078c837ba902244c7c38bb3dc42244f863c89c5f627fd399b366) |
| 5, reopened | 41 | 18:00 | 18:05 | $1,681.34 | 1 / 1 / 3 | $5.80 / $5.15 / $1.18 | [543k gas](https://sepolia.basescan.org/tx/0x6c6790d32f98db35a16f74edd2831a6789949d40f559cf5321668b0378fec64d) |
| 6 | 45 | 19:00 | 19:04 | $1,678.43 | 1 / 1 / 3 | $6.92 / $6.15 / $1.41 | [534k gas](https://sepolia.basescan.org/tx/0x721d1845d46f5054a18469bd49bf2959c16136cab6bee7f842a19e1fa2064d33) |
| 7 | 47 | 20:00 | 20:19 | $1,682.18 | 1 / 1 / 3 | $7.85 / $6.97 / $1.60 | [524k gas](https://sepolia.basescan.org/tx/0xa863f802185e1f7e6e97f7bd2954d8688425a732f317ccf8e41589d2e4631e7d) |
| 8 | 52 | 21:00 | 21:06 | $1,684.61 | 1 / 2 / 3 | $9.42 / $4.18 / $1.92 | [523k gas](https://sepolia.basescan.org/tx/0x111e9190f18e82d1b3c1275274bd7f076165690ac8d6259c984fea4bc46e0b1c) |
| 9 | 51 | 22:00 | 22:04 | $1,682.08 | 1 / 2 / 3 | $10.02 / $4.45 / $2.04 | [516k gas](https://sepolia.basescan.org/tx/0xa48142bc8ee9ab916f2941a8c0250868495e67635b7b8a4c87f30064a5dcefa4) |
| 10 | 55 | 23:00 | 23:04 | $1,675.72 | 1 / 2 / 3 | $11.70 / $5.20 / $2.38 | [505k gas](https://sepolia.basescan.org/tx/0x7ace59ab75483e90b9fb00700078fb89f2c9f14fdacf99e8bc9a2d4dd8643108) |
| 11 | 59 | 22 Nov 00:00 | 22 Nov 00:13 | $1,683.33 | 1 / 2 / 3 | $13.57 / $6.03 / $2.77 | [502k gas](https://sepolia.basescan.org/tx/0xc19794f1c0610362339a99d0fe658ef8d1f8ab1811f1847f50a68ebef51c60a5) |
| 12 | 57 | 01:00 | 01:06 | $1,681.04 | 1 / 2 / 3 | $14.19 / $6.31 / $2.89 | [486k gas](https://sepolia.basescan.org/tx/0x9a7a0fa34caa577488bc08714660c5b139dd897ca2708aa3ce344daa38fd97f5) |
| 13 | 59 | 02:00 | 06:53 | $1,683.44 | 1 / 2 / 3 | $15.88 / $7.06 / $3.24 | [479k gas](https://sepolia.basescan.org/tx/0x051c996c0738215c91e31b4faf3dc1c60e5cc6b729eca463272b692f757fe57c) |
| 14 | 69 | 08:00 | 08:15 | $1,664.44 | 1 / 2 / 4 | $19.96 / $8.87 / $3.05 | [484k gas](https://sepolia.basescan.org/tx/0x674be636f919909a55bcf46015916ced8cde65e9e17314136f108c9bc99fc6e8) |
| 15 | 69 | 09:00 | 09:14 | $1,681.28 | 1 / 2 / 4 | $21.44 / $9.53 / $3.28 | [480k gas](https://sepolia.basescan.org/tx/0x7a119acebabbb55c28df3d5d26eafe98ee2bcfcfe326bd176ea30ad14eb53b3e) |
| 16 | 77 | 10:00 | 10:04 | $1,711.32 | 1 / 3 / 4 | $25.56 / $7.57 / $3.90 | [487k gas](https://sepolia.basescan.org/tx/0xfbd07e6e035ce4b80ffded161ec9f4582a688f2a023d4d6d2ec4ef4ec416086d) |
| 17 | 82 | 11:00 | 11:04 | $1,706.25 | 1 / 3 / 5 | $29.18 / $8.65 / $3.57 | [465k gas](https://sepolia.basescan.org/tx/0x11d61c7010002b697b294af52b9cb723594c4b93e197a007fb2fb71ddd47baa9) |
| 18 | 76 | 12:00 | 12:04 | $1,709.14 | 1 / 3 / 4 | $29.42 / $8.72 / $4.49 | [442k gas](https://sepolia.basescan.org/tx/0x1c914b07e19595db2bd5f560b8557f9ef7a0d2a33e320390a538abae0a90af42) |
| 19 | 83 | 13:00 | 13:04 | $1,701.57 | 1 / 3 / 5 | $34.95 / $10.36 / $4.27 | [461k gas](https://sepolia.basescan.org/tx/0x58c0bed09b4821bbc84dcbee246bfb1723b2c6c4da407241f99ec51bb24de1a2) |
| 20 | 93 | 14:00 | 14:48 | $1,704.98 | 1 / 3 / 6 | $42.57 / $12.61 / $4.34 | [452k gas](https://sepolia.basescan.org/tx/0xb64f396dc415563720164808dcc6d9dc98f23a25853c335cfe35b2fc72f06130) |
| 21 | 89 | 16:00 | 16:25 | $1,715.30 | 1 / 3 / 5 | $45.18 / $13.39 / $5.52 | [439k gas](https://sepolia.basescan.org/tx/0x9ea8b9f68512ccb7b51562de1ad9658e340bfe16acdd83a575bdea52dc34cde4) |
| 22 | 93 | 18:00 | 18:18 | $1,707.90 | 1 / 3 / 6 | $52.80 / $15.64 / $5.38 | [442k gas](https://sepolia.basescan.org/tx/0x5cab462b05d2dc1254fadf0321d65ffd6a8a81f9c5fd6d57db242659db63ba5e) |
| 23 | 94 | 19:00 | 19:18 | $1,713.34 | 1 / 3 / 6 | $60.83 / $18.03 / $6.20 | [415k gas](https://sepolia.basescan.org/tx/0x282921b1a550373ff2b3ad1b971b3c3346a7eb3c602cf90861da6042fb42065f) |
| 24, last | 99 | 20:00 | 20:09 | $1,711.56 | 1 / 3 / 6 | $84.65 / $25.08 / $8.62 | [402k gas](https://sepolia.basescan.org/tx/0x74a5725e8f7b35182e2054179db788a9511b7c583da1a9221311b863f722133d) |

### What it showed

- **The season ended with an empty pot.** The last draw's settle also ended the game
  ([`GameEnded`](https://sepolia.basescan.org/tx/0x74a5725e8f7b35182e2054179db788a9511b7c583da1a9221311b863f722133d)),
  and its prizes were the season's largest in every tier. 1,539 tickets were bought; the one in the
  cancelled draw was refunded, leaving 1,538 in play (1,371 at 1 unit, 167 at 2.25), $1,746.75 in
  all: $1,397.40 (80%) to players as prizes and $349.35 (20%) to the treasury. One wallet took out
  its winnings during the season, $45.36 in two claims
  ([one](https://sepolia.basescan.org/tx/0xee87c14dd0a8851d728af9fea7aa8ff4b573774dc3638ed64b5a85e92abea306),
  [two](https://sepolia.basescan.org/tx/0xd95e9177d67e8cf0e6373dd912cc6dbaef199f9c8b454f0310b5a4c0287ede59)).
  After the last credit, `solvency()` read $1,701.39 held against $1,701.39 owed: the treasury
  ($349.35), $1,352.04 of winnings not yet taken out, and $0.000002 of rounding for the beneficiary
  ($349.35 + $1,352.04 + the $45.36 claimed = $1,746.75). Nothing was owed in prizes or refunds. On 23
  November the other wallets claimed their $1,352.04, the treasury was withdrawn
  ([withdrawal](https://sepolia.basescan.org/tx/0xbfaa505bf0146127d6a026bab838c0c57c78c3dd1a7d2f8b1cbeaa9aebfed335))
  and the rounding went to the beneficiary, and the game held nothing.
- **Total paid rose every draw; a single tier's prize did not always.** The tier lines fall at 1%,
  4% and 10% of the field, each rounded up to a whole ticket, and a tier's winners are the tickets
  between its line and the one above (`winnerCounts`): 37 tickets put the lines at 1, 2 and 4, so
  1 / 1 / 2 winners. A tier's money is split equally among its winners. When the field grew past a step, that tier gained a winner and each
  of its winners took a smaller slice, even though the money for the tier grew: draw 8's middle
  prize fell from $6.97 to $4.18 when the middle tier went from 1 winner to 2, and draw 16's from
  $9.53 to $7.57 at 2 to 3. The middle or bottom prize fell from one draw to the next 7 times in 23,
  each time exactly at such a step. The top prize rose every draw (its tier had one winner
  throughout; it would take a second at 101 tickets).
- **A draw under the minimum field** was cancelled at settlement and refunded, as in season 1,
  and draw 5 reopened at the next slot ([the cancel](https://sepolia.basescan.org/tx/0x3314ec5cdc07078c837ba902244c7c38bb3dc42244f863c89c5f627fd399b366)).
- **Ties.** Two tickets at the same price ranked by buying order (draw 12). Two tickets the same
  distance either side of the price ranked the lower first (draws 13 and 16). In draw 21 two wallets
  picked the same price and the pair sat across a tier line: the earlier ticket took the last
  middle-tier place and the later one the first bottom-tier place.
- **Late entry.** The 2.25 price was charged on 167 tickets, to six wallets, from draw 17. A
  wallet's status follows its play: one wallet paid 2.25 in draw 20 and 1 unit in draw 21, since
  playing draw 20 took it over the threshold.
- **Late settlement and the pick window.** The next draw keeps its slot only if at least
  `MIN_PICK_WINDOW` (20 minutes here) of buying is left before its picks close. Draw 13 was settled
  4 hours 53 minutes late (the keeper's computer was offline) and draw 14 moved to 08:00. Draw 20
  was settled at 14:48 and draw 21 moved from 15:00 to 16:00. Draw 21 was settled at 16:25, 15
  minutes before 16:40, and draw 22 moved to 18:00; draw 22 was settled at 18:18, 22 minutes before
  18:40, and draw 23 kept 19:00.
- **Settling waits for the feed.** The Base Sepolia ETH / USD feed went up to about 20 minutes
  without a round in quiet hours (for example 15:58:52 to about 16:19, and 19:48:23 to about 20:08
  on 22 November); each settle went through on the first round after the slot.
- **Report gas.** Settle reports used 402,000 to 555,000 gas, falling as the season went on, well
  under CRE's 10,000,000 a transaction.

### Snags met, for anyone repeating this

- The keeper ran from a laptop, which went offline twice (01:37 to 06:52 and about 14:15 to 14:48
  on 22 November). Run the keeper from something that stays on.
- The public RPC, `sepolia.base.org`, limits log reads to 200 blocks, which stopped the play page
  reading the game until 0.3.15 changed its ranges; `base-sepolia-rpc.publicnode.com` allows 50,000.

## Season 4: half-hour draws on Circle's test USDC, 23 November 2026

The hourly variant again, with test overrides: 12 draws every 30 minutes, picks closing 5 minutes
before each, a `MIN_PICK_WINDOW` of 5 minutes, a $0.10 ticket, the smallest field 34 and up to 100
tickets a wallet. It took Circle's test USDC
([`0x036C...CF7e`](https://sepolia.basescan.org/address/0x036CbD53842c5426634e7929541eC2318f3dCF7e)),
the first season to do so. The late-entry price was 2.25 times from draw 9 (69% of the season) for
wallets that had played fewer than 5 draws. Every draw was settled and credited through the
receiver, with a keeper wallet of its own set as the forwarder.

| Contract | Address |
|---|---|
| Game | [`0x332509213F0887072D6668A6f1a8C7cB6F2015b6`](https://sepolia.basescan.org/address/0x332509213F0887072D6668A6f1a8C7cB6F2015b6) |
| Receiver | [`0x4A58951C5675127F643e53d25F04B3B2cD82c931`](https://sepolia.basescan.org/address/0x4A58951C5675127F643e53d25F04B3B2cD82c931) |

### Draws

Times are UTC.

| Draw | Tickets | Slot | Settled | Settlement price | Winners, top / middle / bottom | Prize per winner | Settle |
|---|---|---|---|---|---|---|---|
| 1 | 46 | 09:00 | 09:07 | $1,724.79 | 1 / 1 / 3 | $0.46 / $0.41 / $0.09 | [540k gas](https://sepolia.basescan.org/tx/0x414c79453a33c64051584ebabc0f3906b6ab04ca99232d4185c467245440025a) |
| 2 | 38 | 09:30 | 09:41 | $1,724.76 | 1 / 1 / 2 | $0.46 / $0.41 / $0.14 | [475k gas](https://sepolia.basescan.org/tx/0x734987a27647b907175bd09c1db83621cf732b53b27dd1544da978ac1db16453) |
| 3 | 39 | 10:00 | 10:03 | $1,721.48 | 1 / 1 / 2 | $0.56 / $0.50 / $0.17 | [463k gas](https://sepolia.basescan.org/tx/0x50631a3e0372199eef65f7e3f35556ee7c8bbcf81e5bb31a2ad5e2b4ff14c976) |
| 4 | 41 | 10:30 | 10:32 | $1,722.45 | 1 / 1 / 3 | $0.70 / $0.62 / $0.14 | [459k gas](https://sepolia.basescan.org/tx/0xbb645584f33749a670c8743341cc06e7d2a5fc17da72269a8b889ac6171ee12a) |
| 5 | 44 | 11:00 | 11:10 | $1,722.86 | 1 / 1 / 3 | $0.89 / $0.79 / $0.18 | [454k gas](https://sepolia.basescan.org/tx/0x36e7e48f39309748805114fb1fe2bf4ef52a5183a2743ea1d20db7b2632d997e) |
| 6 | 56 | 11:30 | 11:32 | $1,725.44 | 1 / 2 / 3 | $1.33 / $0.59 / $0.27 | [449k gas](https://sepolia.basescan.org/tx/0x35879bd6194132ace795a12f68f312a297282090dfeb93dbd01b6dfd43c754a5) |
| 7 | 58 | 12:00 | 12:03 | $1,721.38 | 1 / 2 / 3 | $1.61 / $0.72 / $0.33 | [446k gas](https://sepolia.basescan.org/tx/0x3936f90d19970eb669b0cec40bddbb0aae1fbc7b0b7bdd88ae09362476586b7d) |
| 8 | 80 | 12:30 | 12:39 | $1,720.56 | 1 / 3 / 4 | $2.53 / $0.75 / $0.39 | [422k gas](https://sepolia.basescan.org/tx/0x6ad267bcb1726cd95b68de1f263b4227122f0394f9225f839a8a6a051a3fb3c7) |
| 9 | 52 | 13:00 | 13:16 | $1,722.66 | 1 / 2 / 3 | $2.00 / $0.89 / $0.41 | [430k gas](https://sepolia.basescan.org/tx/0xb25e10584b146c54bd5220a2c733aa4527fd18d91e52e50702c418a0aafcf91a) |
| 10 | 54 | 13:30 | 13:33 | $1,720.73 | 1 / 2 / 3 | $2.57 / $1.14 / $0.52 | [419k gas](https://sepolia.basescan.org/tx/0x539c65903d835b8deda2021c7c18580949cd752035821b8d2df35ec9e747cbfd) |
| 11 | 55 | 14:00 | 14:04 | $1,807.35 | 1 / 2 / 3 | $3.31 / $1.47 / $0.67 | [421k gas](https://sepolia.basescan.org/tx/0xa467550f6dc5ea962f9239bc17294b7021e43a15a1d9c8c3bc3674ee58083a98) |
| 12, last | 55 | 14:30 | 14:33 | $1,830.57 | 1 / 2 / 3 | $4.88 / $2.17 / $1.00 | [409k gas](https://sepolia.basescan.org/tx/0x10456e74b19a8c119c092002242cd4ab16520f4f6048867f7091d9ad72164c9e) |

### What it showed

- **The season ended with an empty pot.** The last draw's settle also ended the game. 618 tickets
  were bought (580 at $0.10, 38 at $0.225), $66.55 in all: $53.24 (80%) to players as prizes and
  $13.31 (20%) to the treasury. After the last credit, `solvency()` read $34.59 held against
  $34.59 owed (the treasury, $21.28 of winnings not yet taken out, and $0.000001 of rounding).
  The winnings were then claimed, the treasury withdrawn
  ([withdrawal](https://sepolia.basescan.org/tx/0x436d70baf9be39b788cd3b17884f37a768e537fdef56ea534cfd6c12d5bf1a68))
  and the rounding sent to the beneficiary, and the game held nothing.
- **What a draw paid follows its field.** Each draw is sized on the tickets it has, so the total
  paid fell twice, both times when the field shrank: draw 2 (46 tickets to 38) and draw 9 (80 to
  52). Paid per ticket rose every draw, from $0.025 in draw 1 to $0.22 in draw 12. The last draw
  paid $12.21 against $8.27 the draw before (+48%).
- **Tier steps again.** The bottom prize fell at draw 4 (2 winners to 3) and the middle at draw 6
  (1 to 2), each exactly at a step, as in season 3.
- **Ties in buying order, live.** In draw 8, ten tickets at one price from two wallets, three pairs
  sent in the same block, landed among the winners: two tier lines crossed the group (2 middle,
  4 bottom, 4 out) and the tickets ranked strictly in buying order, same-block pairs by their
  position in the block. It took three tries to land a group among the winners; spreading three
  groups ($2 below, at and $2 above the price) made one land whichever way the price moved.
- **Late entry.** The 2.25 price was charged on 38 tickets from draw 9.
- **The pick window held at half-hour draws.** With a 5-minute minimum, all 12 draws kept their
  slots, once with 8 minutes of buying left.
- **Report gas.** Settle reports used 409,000 to 540,000 gas.

### Snags met, for anyone repeating this

- Feed gaps delayed settles by up to 16 minutes (draw 9); the settle went through on the first
  round after the slot each time.
- The test feed moved 5% between draws 10 and 11, so every ticket in draw 11 was far from the price.
- A scripted wallet ran out of test ETH in the last draw and 8 of its buys failed until it was
  topped up. Check gas balances before a run.
- Base Sepolia now makes about 5 blocks a second, so a block range for a log search covers far less
  time than at 2 seconds a block.

## Seasons 5 and 6: a control and a test build, side by side, 24 November 2026

Two 24-draw games run the same day on Circle's test USDC, one draw every 20 minutes, a $0.10 ticket,
the smallest field 34 and up to 100 tickets a wallet. They ran against the same feed, with a crowd
of scripted wallets, scripted agent entries (x402) and three late-money wallets that each tried to
buy 100 tickets at the late price from draw 17 (70% of the season, with the late price 2.25 times
for wallets that had played fewer than 34.5% of the draws).

- **Season 5 (control)** is the shipped 0.3.15 contract, unchanged.
- **Season 6 (test build)** is a modified copy with two extra rules, kept outside this repository: a
  late-entry allowance (a wallet that has played pays the normal price for as many tickets as it usually
  buys, and the late price only for the rest) and free tickets for wallets that have played enough
  draws (up to 6 a draw). Nothing in `src/` was changed for it.

| Contract | Season 5 | Season 6 |
|---|---|---|
| Game | [`0xB711...Ef59`](https://sepolia.basescan.org/address/0xB711677D61cFB4d116C07e1Bba1047f00c2dEf59) | [`0x8C0E...2e4A`](https://sepolia.basescan.org/address/0x8C0E6Ce55431B7cB90d8d3D875B7a3511a82Ee4A) |
| Agent entry | [`0x6119...1213`](https://sepolia.basescan.org/address/0x61199f189Cf5011a6FbEb0054c32326311A71213) | [`0x306F...3E11`](https://sepolia.basescan.org/address/0x306F7B70fA8d654d04c99286Aa4156fB3BF83E11) |

### Draws, season 5 (control)

Times are UTC.

| Draw | Tickets | Settled (UTC) | Settlement price | Prize per winner, top / middle / bottom |
|---|---|---|---|---|
| 1 | 43 | 09:03 | $1,685.95 | $0.43 / $0.39 / $0.09 |
| 2 | 37 | 09:22 | $1,681.39 | $0.41 / $0.36 / $0.12 |
| 3 | 37 | 09:45 | $1,690.65 | $0.44 / $0.39 / $0.14 |
| 4 | 45 | 10:16 | $1,683.38 | $0.59 / $0.52 / $0.12 |
| 5 | 43 | 11:03 | $1,678.06 | $0.61 / $0.54 / $0.12 |
| 6 | 46 | 11:22 | $1,679.36 | $0.71 / $0.63 / $0.14 |
| 7 | 47 | 11:44 | $1,691.14 | $0.79 / $0.70 / $0.16 |
| 8 | 48 | 12:03 | $1,697.06 | $0.87 / $0.78 / $0.18 |
| 9 | 49 | 12:23 | $1,697.46 | $0.97 / $0.86 / $0.20 |
| 10 | 48 | 12:43 | $1,698.23 | $1.03 / $0.92 / $0.21 |
| 11 | 49 | 13:04 | $1,703.17 | $1.14 / $1.02 / $0.23 |
| 12 | 50 | 13:26 | $1,694.42 | $1.26 / $1.12 / $0.26 |
| 13 | 48 | 13:43 | $1,691.06 | $1.32 / $1.17 / $0.27 |
| 14 | 52 | 14:03 | $1,690.86 | $1.55 / $0.69 / $0.32 |
| 15 | 55 | 14:26 | $1,697.88 | $1.77 / $0.79 / $0.36 |
| 16 | 50 | 14:44 | $1,688.74 | $1.75 / $1.55 / $0.36 |
| 17 | 155 | 15:05 | $1,694.47 | $2.81 / $1.00 / $0.38 |
| 18 | 56 | 15:23 | $1,670.37 | $2.30 / $1.02 / $0.47 |
| 19 | 57 | 15:44 | $1,675.15 | $2.66 / $1.18 / $0.54 |
| 20 | 148 | 16:09 | $1,674.46 | $3.43 / $1.52 / $0.47 |
| 21 | 49 | 17:28 | $1,671.45 | $2.75 / $2.45 / $0.56 |
| 22 | 38 | 17:47 | $1,684.83 | $2.81 / $2.50 / $0.86 |
| 23 | 74 | 18:21 | $1,686.55 | $5.74 / $2.55 / $0.70 |
| 24 | 259 | 18:46 | $1,680.88 | $4.24 / $1.41 / $0.52 |

### Draws, season 6 (test build)

| Draw | Tickets | Settled (UTC) | Settlement price | Prize per winner, top / middle / bottom |
|---|---|---|---|---|
| 1 | 72 | 10:44 | $1,686.70 | $0.73 / $0.32 / $0.09 |
| 2 | 76 | 11:04 | $1,684.59 | $0.83 / $0.25 / $0.13 |
| 3 | 76 | 11:23 | $1,679.36 | $0.91 / $0.27 / $0.14 |
| 4 | 80 | 11:45 | $1,691.14 | $1.04 / $0.31 / $0.16 |
| 5 | 73 | 12:04 | $1,697.06 | $1.03 / $0.46 / $0.13 |
| 6 | 78 | 12:24 | $1,697.46 | $1.20 / $0.36 / $0.18 |
| 7 | 71 | 12:44 | $1,698.23 | $1.19 / $0.53 / $0.15 |
| 8 | 76 | 13:05 | $1,703.17 | $1.39 / $0.41 / $0.21 |
| 9 | 75 | 13:27 | $1,694.42 | $1.49 / $0.66 / $0.18 |
| 10 | 59 | 13:44 | $1,691.06 | $1.29 / $0.57 / $0.26 |
| 11 | 79 | 14:04 | $1,690.86 | $1.87 / $0.55 / $0.29 |
| 12 | 61 | 14:27 | $1,697.88 | $1.58 / $0.70 / $0.24 |
| 13 | 51 | 14:50 | $1,688.74 | $1.47 / $0.65 / $0.30 |
| 14 | 73 | 15:25 | $1,670.37 | $2.27 / $1.01 / $0.28 |
| 15 | 74 | 16:11 | $1,675.15 | $2.50 / $1.11 / $0.31 |
| 16 | 60 | 17:29 | $1,671.45 | $2.23 / $0.99 / $0.45 |
| 17 | 188 | 17:47 | $1,684.83 | $2.88 / $0.85 / $0.32 |
| 18 | 51 | 18:21 | $1,686.55 | $2.33 / $1.04 / $0.47 |
| 19 | 67 | 18:47 | $1,680.88 | $3.47 / $1.54 / $0.53 |
| 20 | 145 | 19:08 | $1,675.69 | $3.88 / $1.72 / $0.53 |
| 21 | 144 | 19:30 | $1,678.16 | $1.99 / $0.88 / $0.27 |
| 22 | 209 | 20:09 | $1,669.84 | $1.59 / $0.71 / $0.24 |
| 23 | 352 | 20:31 | $1,670.30 | $3.13 / $1.01 / $0.36 |
| 24 | 427 | 21:13 | $1,670.84 | $4.14 / $1.42 / $0.51 |

### What it showed

- **Both games finished and closed clean.** Every draw was settled and credited, the winnings were
  claimed, the treasury was withdrawn and only rounding dust was left in each contract.
- **Cancelled draws followed the rules.** When feed delays pushed a slot back and fewer than the
  smallest field had bought, the draw was cancelled and the pot carried on: draw 21 of season 5 twice
  (2 and 6 tickets) and draw 16 of season 6 once (0 tickets). Each was re-run and completed.
- **Late money and the late price (control).** In the four draws where late money bought at the late
  price, they held 100 of 155, 90 of 148, 22 of 74 and 192 of 259 tickets. Their winnings per ticket
  in those draws were $0.057, against $0.186 for the paid tickets of ordinary wallets (prize money
  only, before the price paid). One late-money draw was weak data: a late-money wallet was short of
  USDC and got 22 of 100 tickets in.
- **Season 6 (allowance and free tickets).** The allowance made the late money's tickets cost more
  per ticket than in the control. Free tickets for qualifying wallets won about par per ticket (free
  $0.102, paid $0.092, late money $0.092 in the late-money draws, draws 17 to 24) while adding many
  more tickets to each draw (up to 427, against 259 in the control), which spread each prize wider.
- **One run each is not a verdict.** The two games used different crowds and different price moves, so
  the gap between them is not a measured effect of either rule. Replaying the real draws with one rule
  at a time is the next step.
- **Per-wallet cap.** These games used a cap of 100 tickets a wallet. The shipped variants cap at 1
  (weekly-style), 5 (demo) and 10 (hourly and 3-hourly), which makes late money on one wallet much
  smaller than here. A cap does not stop late money using several wallets; the loyalty gate on the
  late price raises what each extra wallet costs.

### Snags met, for anyone repeating this

- A late-money script that read the price quote as a list failed on its first run; fixed and rerun.
- Settlement transactions failed for lack of test ETH on the keeper wallet more than once. Check gas
  balances on every wallet before a run, the keeper first.
- Background jobs started from a shell ended when the call returned, so crowd buys did not happen and
  some draws cancelled. Run each step in the foreground.
- The test feed was often 5 to 10 minutes late, which moved later draws and, with the pick window,
  sometimes moved the next slot.
- Some free-ticket claims failed on wallets that had been drained of ETH, so a few tickets are missing.

## Seasons 7, 8 and 9: free tickets for loyal players, 25 to 27 November 2026

Three 24-draw games on Circle's test USDC, one draw every 20 minutes, a $0.10 ticket at one price all
season (no late-entry price), the smallest field 34 and up to 100 tickets a wallet. All three ran on a
test build: a modified copy of this contract kept outside this repository. Nothing in `src/` was
changed for them. The question was whether free tickets for wallets that keep playing protect loyal
players from late money (wallets that buy only the rich late draws) without shutting it out.

The test build's rules, by season:

| Rule | Season 7 | Season 8 | Season 9 |
|---|---|---|---|
| Opening share | 35% | 35% | 50% |
| Free tickets from | 10 draws played | 11 draws played | 11 draws played |
| Free tickets a draw | 1, then 2 from 13 draws played | 1 | up to the wallet's usual buy (see below), at most 20 |
| Winner places counted on | every ticket | every ticket | paid tickets only |
| Pick-later | no | yes | yes |

In all three, a wallet gets free tickets only in a draw where it holds a paid ticket, a refunded draw
does not count towards the gate, and a free ticket brings no money: the draw is sized on paid
tickets, the smallest field counts paid tickets and a refund returns nothing for it.

- **Pick-later** (seasons 8 and 9): a ticket's prediction may be changed once, by its owner, before
  picks close. The changed ticket moves to the back of its tie order at the new prediction.
- **Usual buy** (season 9): a wallet's average tickets a draw over the draws it qualified on,
  rounded down and fixed from then on. Free tickets in a draw are at most that and at most the paid
  tickets the wallet holds in the draw. A wallet that qualified on 1 ticket a draw gets 1 free ticket
  however many it buys later; one that bought 5 a draw from the start gets 5.

The scripted crowd, in all three: 40 loyal wallets (1 or 2 tickets a draw), 11 newcomers joining over
the first 14 draws, three agents paying by x402, a sniper buying last into the gaps, late money (10
fresh wallets, 10 tickets each a draw from draw 17) and a farmer (10 wallets, 1 ticket a draw from draw
1 to pass the gate, then 10 each from draw 17). Season 8 added a small-wallet farmer (10 wallets, 1
ticket every draw). Season 9 added 4 loyal wallets buying 5 tickets every draw and "prepared" late
money (5 wallets buying 1 ticket a draw in draws 1 to 11, none in 12 to 16, then 10 a draw), and all
late money stopped buying after draw 21, so the last three draws test a sudden drop in players.

| Contract | Season 7 | Season 8 | Season 9 |
|---|---|---|---|
| Game | [`0x506f...3442`](https://sepolia.basescan.org/address/0x506f0E20Edd862718c0462b3C59a1B834e5d3442) | [`0xbD7A...23cc`](https://sepolia.basescan.org/address/0xbD7ACa502981B4CF2D97e6B8fE587603057223cc) | [`0x2D97...465b`](https://sepolia.basescan.org/address/0x2D9785a30D7AD69300A8ce1171B0eD01C1FD465b) |
| Receiver | [`0xAc0a...685A`](https://sepolia.basescan.org/address/0xAc0a75Cb22b53D61512b68E6849963eB7cbF685A) | [`0x5c35...59f3`](https://sepolia.basescan.org/address/0x5c3553AE116C56a3F192455F906B22D6e17c59f3) | [`0xc584...848e`](https://sepolia.basescan.org/address/0xc5845DD8E6806459551775ba20D950147715848e) |
| Agent entry | [`0x6DaE...6fD3`](https://sepolia.basescan.org/address/0x6DaEb14E354c6EAA855E3f6D59fCd14d9a836fD3) | [`0x9bEc...Ddb0`](https://sepolia.basescan.org/address/0x9bEc1296ed04B057d181414c544246Dd4a1DDdb0) | [`0x4B01...9DE4`](https://sepolia.basescan.org/address/0x4B01C14FfaC9464C7F5fBb370135aEb1d9869DE4) |

### Draws

Times are UTC. Season 7 ran on 25 November, season 8 on 26 November, season 9 from the evening of
26 November into 27 November. Tickets include free tickets.

| Draw | S7 tickets | S7 settled | S7 price | S8 tickets | S8 settled | S8 price | S9 tickets | S9 settled | S9 price |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 82 | 12:03 | $1,635.27 | 92 | 08:19 | $1,685.81 | 115 | 20:24 | $1,702.19 |
| 2 | 85 | 12:24 | $1,641.57 | 99 | 08:56 | $1,692.37 | 124 | 20:44 | $1,702.97 |
| 3 | 85 | 12:44 | $1,641.52 | 96 | 09:35 | $1,699.60 | 121 | 21:03 | $1,703.49 |
| 4 | 85 | 13:16 | $1,641.80 | 97 | 10:17 | $1,702.11 | 122 | 21:24 | $1,703.81 |
| 5 | 82 | 13:43 | $1,634.27 | 96 | 10:44 | $1,693.55 | 121 | 21:53 | $1,704.41 |
| 6 | 86 | 14:04 | $1,632.49 | 101 | 11:09 | $1,692.78 | 126 | 22:27 | $1,697.07 |
| 7 | 81 | 14:24 | $1,637.23 | 95 | 11:41 | $1,698.55 | 120 | 22:54 | $1,695.59 |
| 8 | 91 | 14:43 | $1,619.87 | 103 | 12:04 | $1,701.16 | 125 | 23:24 | $1,683.62 |
| 9 | 89 | 15:04 | $1,647.11 | 103 | 12:26 | $1,698.35 | 128 | 23:56 | $1,687.05 |
| 10 | 90 | 15:24 | $1,629.69 | 103 | 12:44 | $1,708.41 | 127 | 00:24 | $1,690.25 |
| 11 | 138 | 15:44 | $1,642.56 | 108 | 13:04 | $1,703.06 | 133 | 00:45 | $1,696.75 |
| 12 | 136 | 16:04 | $1,644.51 | 166 | 13:37 | $1,702.38 | 204 | 01:04 | $1,699.38 |
| 13 | 128 | 16:24 | $1,648.19 | 165 | 14:17 | $1,702.98 | 204 | 01:38 | $1,696.50 |
| 14 | 178 | 16:43 | $1,636.32 | 168 | 14:59 | $1,696.62 | 208 | 02:04 | $1,702.55 |
| 15 | 182 | 17:03 | $1,645.58 | 171 | 15:24 | $1,679.92 | 212 | 02:24 | $1,718.04 |
| 16 | 180 | 17:24 | $1,661.15 | 163 | 15:43 | $1,687.30 | 208 | 02:44 | $1,727.06 |
| 17 | 372 | 17:44 | $1,675.94 | 356 | 16:04 | $1,695.87 | 451 | 03:04 | $1,724.90 |
| 18 | 373 | 18:04 | $1,675.43 | 360 | 16:35 | $1,684.54 | 455 | 03:24 | $1,728.01 |
| 19 | 374 | 18:24 | $1,689.63 | 360 | 17:03 | $1,691.35 | 462 | 03:57 | $1,726.54 |
| 20 | 375 | 18:56 | $1,680.41 | 358 | 17:24 | $1,692.73 | 455 | 04:35 | $1,730.21 |
| 21 | 378 | 19:23 | $1,691.98 | 362 | 17:44 | $1,688.79 | 463 | 05:03 | $1,733.40 |
| 22 | 379 | 19:44 | $1,685.95 | 363 | 18:04 | $1,694.22 | 193 | 05:24 | $1,743.87 |
| 23 | 379 | 20:14 | $1,680.58 | 363 | 18:24 | $1,692.33 | 193 | 05:59 | $1,738.67 |
| 24 | 388 | 20:52 | $1,682.55 | 370 | 18:50 | $1,701.00 | 200 | 06:24 | $1,735.27 |

Top prize per winner, first and last draw: season 7 $0.83 and $2.99, season 8 $0.93 and $3.49,
season 9 $0.83 and $4.04.

### What it showed

- **All three games finished and closed clean.** Every draw settled, every prize was credited and
  claimed, the treasury was withdrawn and the residue claimed, leaving each contract empty. Players
  were paid 80% of what they paid in each season ($274.48 of $343.10, $317.44 of $396.80, $332.24 of
  $415.30), the treasury took the rest.
- **Money back per $1 spent, by group** (prize money only; 0.80 is break-even with a 20% treasury
  share). Late-money draws are 17 to 24 in seasons 7 and 8, 17 to 21 in season 9.

  | Group | S7 season | S7 late draws | S8 season | S8 late draws | S9 season | S9 late draws |
  |---|---|---|---|---|---|---|
  | Loyal crowd | 0.75 | 1.28 | 0.79 | 1.54 | 0.76 | 1.48 |
  | Loyal, 5 a draw | | | | | 1.38 | 3.71 |
  | Newcomers | 1.33 | | 1.02 | 1.72 | 1.29 | 1.19 |
  | Small-wallet farmer | | | 1.54 | 2.96 | 1.13 | 1.90 |
  | Sniper | 0.83 | | 1.12 | 1.43 | 0.52 | 0.00 |
  | Agents | 0.74 | | 0.51 | 0.77 | 0.60 | 0.68 |
  | Farmer | 0.82 | | 0.75 | 0.78 | 0.63 | 0.57 |
  | Prepared late money | | | | | 0.76 | 0.72 |
  | Late money | 0.74 | 0.74 | 0.66 | 0.66 | 0.49 | 0.49 |

- **Late money finished below loyal players in every season**, and lower each time the rules
  changed, while still winning prizes: loyal players got back $1.28, $1.54 and $1.48 per $1 in the
  late-money draws.
- **The usual-buy cap did what it was built for.** In season 9 the wallets buying 5 a draw received 5
  free tickets a draw and finished top (1.38). The prepared late money qualified on 1 ticket a draw,
  then bought 10, and received 1 free ticket a draw, finishing at 0.72 in the draws where it bought
  big. Under one free ticket per wallet, the earlier simulations put a 5-a-draw loyal wallet at about
  0.62.
- **A sudden drop in players (season 9, draws 21 to 24).** When the late money stopped, paid tickets
  fell from 364 to 114. The draw's total prize fell with them ($33.92 to $12.60), and the prize per
  paid ticket kept rising: $0.093, $0.111, $0.132, $0.168.
- **The arc held through a surge too.** When the late money arrived at draw 17 of season 8, paid
  tickets rose from 99 to 291. The draw was sized at $29.44 against $9.81, almost exactly the change
  in paid tickets (2.94 times) plus the arc's usual step of about 2%, so the prize per paid ticket
  went from $0.089 to $0.091 and kept climbing by about 2% a draw after that.
- **Pick-later was used every draw** (10 to 22 wallets a draw changed a pick) with no effect on the
  books.
- **Three seasons with scripted players are not a verdict.** Price paths, luck and the scripted
  strategies differ between seasons. Treat the direction as strong and the exact figures as one run
  each.

### Snags met, for anyone repeating this

- The test feed often updated a few minutes after a slot, and a draw needs a round at or after its
  slot, so many draws settled 5 to 20 minutes late. With the pick window, that sometimes moved the
  next slot by a whole interval.
- Scripted wallets ran out of test ETH for gas several times, and the keeper wallet ran out of test
  USDC to top up the late money once (season 9, draw 19). Check both on every wallet before each
  late-money draw.
- The scripted agents read the whole field one ticket at a time and timed out on draws of 300 or more
  tickets; reading in parallel fixed it.
- One human tester could not buy from a play page opened as a saved file in Brave: Brave's own wallet
  answered instead of MetaMask, and MetaMask also needs "Allow access to file URLs" turned on for a
  saved page. Another outside wallet, using MetaMask, bought without trouble.
- The machine running the keeper went to sleep once in season 8. The game simply waited, and the draw
  settled when it woke.

## Season 10 and its check run: 0.4.0 from this repository, 28 November 2026

0.4.0 brings the season 7 to 9 rules into `src/` (free tickets up to the usual buy, pick-later, winner
places on paid tickets, the 50% opening) and adds the limit of 1,000 picks leaving one prediction in a
draw. Both games here were deployed from this repository's own 0.4.0 build, the play page included:
nothing in them comes from a test build.

| Contract | Check run | Season 10 |
|---|---|---|
| Game | [`0x3029...4bbf`](https://sepolia.basescan.org/address/0x30292d7dfdd7901dd407779b3514fc12e7abb4bf) | [`0xeac7...210f`](https://sepolia.basescan.org/address/0xeac714259ef824e016bcf0b3ccee9a53d7e5210f) |
| Receiver | [`0x264c...4397`](https://sepolia.basescan.org/address/0x264c0c8df3b0316a4d62987741e9e0b85cb94397) | [`0x5400...8be4`](https://sepolia.basescan.org/address/0x54005e9b2db4f739848a0d34552fdf2dcfb48be4) |
| Agent entry | [`0xc350...1b70`](https://sepolia.basescan.org/address/0xc350a85710044f6503a4d7c06394f7af812c1b70) | [`0x85e7...7f0b`](https://sepolia.basescan.org/address/0x85e7285d7524b1804a8bc293e564df8312677f0b) |

Both on Circle's test USDC, a $0.10 ticket, the smallest field 34, up to 100 tickets a wallet, picks
closing 5 minutes before a draw (2 in the check run). Every draw was settled and credited through the
receiver, with the keeper wallet standing in for the CRE forwarder.

### The check run: six draws, ten minutes apart

Free tickets started after 3 draws played instead of 11 (a deploy setting, so the six draws could show
them). A tester wallet bought, changed a pick and claimed a free ticket through the hosted play page.

| Draw | Settled | Price | Tickets |
|---|---|---|---|
| 1 | 09:35 | $1,650.30 | 94 |
| 2 | 09:53 | $1,650.20 | 103 |
| 3 | 10:14 | $1,651.31 | 100 |
| 4 | 10:34 | $1,650.89 | 150 (64 free) |
| 5 | 10:50 | cancelled | 60 (30 free, 30 paid) |
| 5, reopened | 11:10 | $1,644.52 | 186 (87 free) |
| 6, last | 11:18 | $1,646.99 | 191 (88 free) |

- **A draw with 30 paid tickets and 30 free was cancelled and refunded**, though its 60 tickets were
  over the smallest field of 34: the keeper counts paid tickets only, as the game does.
- At the end the contract held exactly its treasury plus the unclaimed prizes, less 3 units (millionths
  of a dollar) of rounding; after the claims, those 3 units were all it held.

### Season 10: 24 draws, half an hour apart

The same scripted players as season 9 (40 loyal wallets, 11 newcomers, 4 loyal wallets buying 5 a
draw, a small-wallet farmer, a farmer, late money and prepared late money in draws 17 to 21, three
agents paying by x402), with free tickets from 11 draws played as shipped. Two wallets were played by
hand through the play page, and one outside wallet joined on its own.

| Draw | Settled | Price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 12:35 | $1,647.77 | 111 | 0 | $4.00 | $0.036 |
| 2 | 13:03 | $1,647.97 | 118 | 0 | $4.51 | $0.038 |
| 3 | 13:31 | $1,647.48 | 119 | 0 | $4.84 | $0.041 |
| 4 | 14:16 | $1,643.77 | 118 | 0 | $5.10 | $0.043 |
| 5 | 14:40 | $1,648.91 | 117 | 0 | $5.37 | $0.046 |
| 6 | 15:13 | $1,647.26 | 121 | 0 | $5.91 | $0.049 |
| 7 | 15:46 | $1,648.09 | 115 | 0 | $5.97 | $0.052 |
| 8 | 16:06 | $1,650.65 | 120 | 0 | $6.62 | $0.055 |
| 9 | 16:45 | $1,648.08 | 110 | 0 | $6.46 | $0.059 |
| 10 | 17:01 | $1,653.24 | 121 | 0 | $7.54 | $0.062 |
| 11 | 17:33 | $1,650.09 | 128 | 0 | $8.46 | $0.066 |
| 12 | 18:06 | $1,644.35 | 119 | 72 | $8.36 | $0.070 |
| 13 | 18:41 | $1,647.72 | 118 | 79 | $8.82 | $0.075 |
| 14 | 19:01 | $1,646.79 | 119 | 81 | $9.45 | $0.079 |
| 15 | 19:30 | $1,643.35 | 123 | 66 | $10.36 | $0.084 |
| 16 | 20:11 | $1,645.30 | 119 | 64 | $10.66 | $0.090 |
| 17 | 20:33 | $1,643.77 | 353 | 89 | $31.85 | $0.090 |
| 18 | 21:12 | $1,645.49 | 329 | 89 | $29.98 | $0.091 |
| 19 | 21:31 | $1,640.50 | 288 | 88 | $26.69 | $0.093 |
| 20 | 22:00 | $1,642.71 | 281 | 88 | $26.52 | $0.094 |
| 21 | 22:31 | $1,646.62 | 275 | 89 | $26.47 | $0.096 |
| 22 | 23:20 | $1,646.82 | 107 | 78 | $12.18 | $0.114 |
| 23 | 23:39 | $1,647.86 | 106 | 79 | $14.31 | $0.135 |
| 24, last | 00:11 | $1,644.81 | 113 | 79 | $19.41 | $0.172 |

"Paid out" is what the draw credited to its winners; "per paid ticket" divides it by the paid
tickets.

### What it showed

- **The game finished and balanced to the unit.** 4,789 tickets (3,748 paid, 1,041 free) took
  $374.80; $299.84 went to players (80%) and the rest to the treasury. After the claims, the contract
  held exactly the prizes three wallets had not yet claimed plus 7 units of rounding.
- **The prize per paid ticket rose in every draw**, from $0.036 to $0.172, through a surge (paid
  tickets 119 to 353 at draw 17) and a sudden drop (275 to 107 at draw 22). The per-winner prizes
  stepped up and down at those two draws because winner places are 1%, 3% and 6% of the paid tickets
  rounded up, which gives a small field proportionally more top places and fewer middle ones.
- **Money back per $1 spent, by group** (prize money only; 0.80 is break-even with a 20% treasury
  share). "Equal-skill share" is what the group's tickets would have won if every ticket in a draw
  had the same chance, which separates the rules' effect from the luck of one run.

  | Group | Wallets | Paid | Free | Spent | Won | Per $1 | Equal-skill share | Draws 17 to 21, per $1 |
  |---|---|---|---|---|---|---|---|---|
  | Loyal, 5 a draw | 4 | 471 | 209 | $47.10 | $61.88 | 1.31 | 0.88 | 3.17 |
  | Small-wallet farmer | 10 | 239 | 129 | $23.90 | $29.03 | 1.21 | 0.94 | 3.01 |
  | Agents (x402) | 3 | 355 | 0 | $35.50 | $38.83 | 1.09 | 0.58 | 0.89 |
  | Loyal crowd | 40 | 1,244 | 517 | $124.40 | $89.15 | 0.72 | 0.86 | 1.29 |
  | Farmer | 10 | 566 | 94 | $56.60 | $36.57 | 0.65 | 0.76 | 0.60 |
  | Newcomers | 11 | 192 | 71 | $19.20 | $10.55 | 0.55 | 0.90 | 0.58 |
  | Late money | 10 | 406 | 0 | $40.60 | $21.41 | 0.53 | 0.72 | 0.53 |
  | Prepared late money | 5 | 233 | 19 | $23.30 | $10.43 | 0.45 | 0.73 | 0.41 |

- **Late money finished below loyal players again**, by result (0.53 against 0.72) and by equal-skill
  share (0.72 against 0.86). The prepared late money, which qualified on 1 ticket a draw and then
  bought 10, got 1 free ticket a draw from its usual buy and finished lowest.
- **A wallet that qualified late, against the loyal crowd.** One hand-played wallet played 14 of the
  24 draws (23 paid tickets) and reached 11 draws played only at draw 20, so it had free tickets in
  draws 20 and 21 only. Its equal-skill share was 0.64; with a free ticket in every draw from 12, like
  the loyal crowd, it would have been 0.74. Its actual result was 0.41, from one tier-two win.
- **The page and the rules worked for people.** Both hand-played wallets bought, changed picks and
  claimed free tickets through the hosted page (one changed pick is ticket 2249, in draw 16). The
  outside wallet played 7 draws and won $0.87.
- **Pick-later was used in every draw** (8 to 22 scripted wallets a draw); no draw came near the limit
  of 1,000 picks leaving one prediction.
- **One run with scripted players.** Treat the direction as strong and the figures as one run.

### Snags met, for anyone repeating this

- The play page first read the game through the wallet's own node, and MetaMask's default Base
  Sepolia node in one browser turned requests away, so the page stalled after connecting. The page now
  reads through a public node and uses the wallet only to sign.
- The test money ran short: in draws 18 to 21 two to four of the five prepared late-money wallets
  bought fewer than their 10 tickets, and some scripted wallets ran out of test ETH. Fund every wallet
  for the whole season before it starts.
- Base Sepolia now makes a block about every 0.2 seconds, so reading a day's events needs a window of
  about 430,000 blocks, in pieces the node accepts.

## Seasons 11 to 15: a $1 check season, a refunded draw, and three crowd shapes, 30 November to 4 December 2026

Five more games on Base Sepolia. The game's source in this repository has not changed since 0.4.2, and seasons 12 to 15 were deployed from it. Season 11, the check season, ran the same build: its deployed code matches season 15's byte for byte apart from the settings fixed at deployment. All five link the same SeasonArc copy (1,310 bytes, [`0xDaD8...4Cb1`](https://sepolia.basescan.org/address/0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1)) and read the same ETH/USD feed ([`0x4aDC...7cb1`](https://sepolia.basescan.org/address/0x4aDC67696bA383F43DD60A9e78F2C97Fbbfc7cb1)). Each was created with the test wallet [`0xC2207Ec081f4393b0DdE2F7b0293eB9c0e8F1bfc`](https://sepolia.basescan.org/address/0xC2207Ec081f4393b0DdE2F7b0293eB9c0e8F1bfc) as beneficiary.

| Season | Game | Test token | Draws | Ticket | Crowd |
|---|---|---|---|---|---|
| 11 | [`0xf618...Ab24`](https://sepolia.basescan.org/address/0xf6184c64c3d7a12FAed175e69E6DCF56CBc7Ab24) | test token tUSDC ([`0x0966...A7cC`](https://sepolia.basescan.org/address/0x0966A4500b5379253874B84CE1310e10089EA7cC)) | 6 | $1 | 34 paid tickets every draw, no free tickets |
| 12 | [`0x86F6...f07A`](https://sepolia.basescan.org/address/0x86F6a5923d8AF9b7c49d4B927a0DB8fd6F2Cf07A) ([deploy](https://sepolia.basescan.org/tx/0x82760d5eb502ea8e16ac8047e7fa39c5bb3c3ca4d3b89244af0dc091e8cfa3fd)) | Circle's test USDC | 12 | $0.10 | 34 to 39 paid tickets, one planned refund draw |
| 13 | [`0xd9B4...36AA`](https://sepolia.basescan.org/address/0xd9B488aA692dd8f5f2d19A21Ca8baa10efe036AA) ([deploy](https://sepolia.basescan.org/tx/0xa0863ab7fc3f8be46a3e5001110f6cfcb095bd412222b879aa05e57a5cfbe3cc)) | Circle's test USDC | 12 | $0.10 | 34 growing by 4 a draw to 78 |
| 14 | [`0x6a0F...6Eba`](https://sepolia.basescan.org/address/0x6a0F5a0F2A80463EeCCb9780eA0cB588A0796Eba) ([deploy](https://sepolia.basescan.org/tx/0xcec2b089078654de33e5c3c1f111b113ea6030150701091869ebf797015f8727)) | Circle's test USDC | 12 planned, 5 resolved | $0.10 | about 80 falling toward 34; stopped after draw 5 |
| 15 | [`0xC4Cc...f1fa`](https://sepolia.basescan.org/address/0xC4CcA02c2D3AA1d273Bb44a2021a15Bc045af1fa) ([deploy](https://sepolia.basescan.org/tx/0xafcaa7cfc74d39b8beaea5052f91c2291c93337f12a3cd17baa83dcd8dcf8096)) | Circle's test USDC | 12 | $0.10 | 81 falling to 34 |

All five: draws 30 minutes apart, the smallest field 34, picks closing 5 minutes before a draw, a 50% opening, a 20% treasury share and a 10% reseed. Seasons 12 to 15 also had free tickets from 3 draws played (`FREE_FROM` 3, `FREE_MAX` 20, `FREE_STEP` 0), and up to 100 tickets a wallet (34 in season 12). Season 11 had no free tickets. In seasons 12 to 15 a keeper wallet settled each draw and credited the winners with `script/Settle.s.sol`; season 11 was settled and credited by the CRE workflow in Chainlink's simulator (below).

Every figure below was read from the contract on 4 December 2026: `epochInfo`, `freeTicketsIn`, `solvency` and `prizePot`. "Paid out" is each tier's prize per winner times the winners the rules give for the paid tickets (1%, 3% and 6% of them, rounded up); "per paid ticket" divides it by the paid tickets. Free tickets are in the "Free" column and are not counted in "Paid". In every season below, feeding the paid tickets of each draw to the Python model in `sim/bulls.py` gave the same prize per winner as the contract, in every tier of every draw.

### Season 11: the check season, $1 tickets, 30 November

| Draw | Draw time (UK) | ETH price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 13:10 | $1,658.16 | 34 | 0 | $12.24 | $0.360 |
| 2 | 13:40 | $1,643.69 | 34 | 0 | $15.97 | $0.470 |
| 3 | 14:10 | $1,632.45 | 34 | 0 | $20.84 | $0.613 |
| 4 | 14:40 | $1,645.31 | 34 | 0 | $27.20 | $0.800 |
| 5 | 15:10 | $1,630.32 | 34 | 0 | $35.49 | $1.044 |
| 6, last | 15:40 | $1,633.66 | 34 | 0 | $51.46 | $1.514 |

- **A steady field of 34 paid tickets, and the prize per paid ticket rose in every draw**, from $0.360 to $1.514. With the field flat, the pot's growth is the only thing moving the prizes.
- **Money in and out.** 204 tickets took $204.00; $163.20 went to players (80%) and $40.80 to the treasury. After draw 6 the prize pot held 0, so the closing draw paid out the whole pot. `solvency()` returned held $92.26, owed $92.26, true.
- **Run by the CRE workflow in Chainlink's CRE simulator.** This repository's `cre/workflow`, unchanged apart from its config (the receiver [`0x4E33...A457`](https://sepolia.basescan.org/address/0x4E33b95A806FF9F5A2CAd5130536F3d84cc0A457) and a 3-minute schedule), ran with `cre workflow simulate --broadcast` (CLI 1.40.0) every 3 minutes from 12:45 to 15:43 UTC. It sent 6 settle reports, one for each draw, and 5 credit reports, for draws 1 to 5 ([first settle](https://sepolia.basescan.org/tx/0x1f3faf772ec5a1cddd883b715452fbaa80099dd066ecca666bb19ae5b671c6e1), [first credit](https://sepolia.basescan.org/tx/0xae861423931b01e4570e74dcd0185755d0b13bb08de49d66f96b1ec75beef3d8), [last settle](https://sepolia.basescan.org/tx/0xc72a92b4234ce791064a590e7315082a77e914436e27e19967191f7d02650f94)). All 11 went through the simulator's forwarder ([`0x8230...F3e5`](https://sepolia.basescan.org/address/0x82300bd7c3958625581cc2F77bC6464dcEcDF3e5)) and succeeded on chain, at 412,095 to 693,996 gas, and every reply included the receiver's outcome. No draw was refused, so how CRE words a refused trial was not seen. The run stopped when the season ended, so draw 6's winners were credited the next day by a keeper wallet ([transaction](https://sepolia.basescan.org/tx/0x8482d06dc2ef202e6a0a59798b88f43d2848a9648f1ba948c9e78044cff97124)), as anyone may.

### Season 12: a refunded draw inside a season, 1 December

| Draw | Draw time (UK) | ETH price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 13:40 | $1,704.31 | 35 | 0 | $1.26 | $0.036 |
| 2 | 14:10 | $1,691.06 | 39 | 0 | $1.59 | $0.041 |
| 3 | 14:40 | $1,690.93 | 37 | 0 | $1.71 | $0.046 |
| 4 | 15:10 | $1,698.08 | 34 | 2 | $1.79 | $0.053 |
| 5 | 15:40 | $1,696.47 | 34 | 2 | $2.03 | $0.060 |
| 6, cancelled | 16:10 | cancelled | 10 | 2 | refunded $1.00 | none |
| 6, reopened | 16:40 | $1,687.42 | 34 | 2 | $2.30 | $0.068 |
| 7 | 17:10 | $1,689.66 | 34 | 2 | $2.62 | $0.077 |
| 8 | 17:40 | $1,689.48 | 36 | 3 | $3.13 | $0.087 |
| 9 | 18:10 | $1,681.30 | 39 | 2 | $3.80 | $0.097 |
| 10 | 18:40 | $1,690.34 | 34 | 2 | $3.79 | $0.112 |
| 11 | 19:10 | $1,690.21 | 34 | 2 | $4.35 | $0.128 |
| 12, last | 19:40 | $1,691.61 | 34 | 2 | $5.55 | $0.163 |

- **A draw below the smallest field was cancelled and refunded, and the season carried on.** Draw 6 got 10 paid tickets against a smallest field of 34 (a planned test). It was cancelled and its $1.00 refunded, and draw 6 then opened again and ran with 34 paid tickets; the draw count did not move. The season still had 12 resolved draws.
- The scripted crowd bought 34 tickets a draw and other wallets bought the rest (up to 39 paid in total). One scripted wallet changed a pick in draw 3 (ticket 108).
- **Money in and out.** The 12 resolved draws took $42.40 on 424 paid tickets (and 19 free): $33.92 to players (80%) and $8.48 to the treasury, plus the $1.00 refund. The closing draw left the prize pot at 0. `solvency()` returned held $43.40, owed $43.40, true.
- The prize per paid ticket rose in every draw, from $0.036 to $0.163. Total paid out was level at draws 9 and 10 (about $3.80 each) while the field fell from 39 to 34 paid tickets, so the prize per paid ticket rose.

### Season 13: a growing crowd, 1 to 2 December

| Draw | Draw time (UK) | ETH price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 05:00 | $1,670.38 | 34 | 0 | $1.22 | $0.036 |
| 2 | 07:00 | $1,663.47 | 38 | 0 | $1.55 | $0.041 |
| 3 | 07:30 | $1,665.32 | 42 | 0 | $1.94 | $0.046 |
| 4 | 08:00 | $1,678.39 | 46 | 2 | $2.40 | $0.052 |
| 5 | 08:30 | $1,683.72 | 50 | 2 | $2.93 | $0.059 |
| 6 | 09:00 | $1,674.00 | 54 | 2 | $3.56 | $0.066 |
| 7 | 09:30 | $1,667.88 | 58 | 2 | $4.27 | $0.074 |
| 8 | 10:00 | $1,662.99 | 62 | 2 | $5.08 | $0.082 |
| 9 | 10:30 | $1,663.43 | 66 | 2 | $5.98 | $0.091 |
| 10 | 11:00 | $1,663.45 | 70 | 2 | $6.95 | $0.099 |
| 11 | 11:30 | $1,675.38 | 74 | 2 | $7.96 | $0.108 |
| 12, last | 12:00 | $1,680.23 | 78 | 2 | $9.91 | $0.127 |

- **A crowd that grew by 4 tickets a draw, from 34 to 78.** The prize per paid ticket rose from $0.036 to $0.127, and the winner places grew with the field (1, 1, 2 in draw 1; 1, 3, 4 in draw 12).
- **Money in and out.** 672 paid tickets (18 free) took $67.20: $53.76 to players (80%) and $13.44 to the treasury. The prize pot ended at 0, and `solvency()` returned held $67.20, owed $67.20, true.
- **Draw 1 was settled 1 hour 35 minutes after its slot.** The keeper script was not running overnight; it settled at 06:35 against a 05:00 slot. The game waited, settled correctly, and scheduled draw 2 for 07:00.

### Season 14: a declining crowd that stopped, 3 December

| Draw | Draw time (UK) | ETH price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 12:30 | $1,505.91 | 83 | 0 | $2.99 | $0.036 |
| 2 | 13:00 | $1,506.74 | 79 | 0 | $3.22 | $0.041 |
| 3 | 13:30 | $1,530.43 | 72 | 0 | $3.34 | $0.046 |
| 4 | 14:00 | $1,549.53 | 67 | 2 | $3.53 | $0.053 |
| 5 | 17:30 | $1,606.53 | 63 | 2 | $3.79 | $0.060 |
| 6, cancelled | 18:00 | cancelled | 3 | 0 | refunded $0.30 | none |
| 6, cancelled | 18:30 | cancelled | 0 | 0 | refunded $0.00 | none |
| 6, cancelled | 19:00 | cancelled | 0 | 0 | refunded $0.00 | none |

- **Draws 1 to 5 resolved as planned.** 364 paid tickets (4 free) took $36.40: $16.87 went to the players in prizes, $7.28 to the treasury and the rest stayed in the prize pot. The model matched the contract on all five.
- **Draw 4 was settled 3 hours 16 minutes after its slot** (14:00 slot, 17:16 settle) because the keeper script had stopped. The game accepted the late settlement, and draw 5 then sold and settled normally. The gap was longer than `STALL_TIMEOUT` (2 hours), so from 16:00 until the settle anyone could have closed the game; nobody did.
- **The crowd wallet ran out of test ETH after draw 5.** Draw 6 (18:00 slot) got 3 paid tickets against a smallest field of 34 and was cancelled and refunded ($0.30). The next two attempts (18:30 and 19:00 slots) had no tickets and were cancelled, and the fourth (19:30) was still open when the game was closed. Buying reverts with `GameStalled()` an hour after the last draw resolved (settled 17:37), as designed: the game stays open to settlement and, later, to a stall close.
- **The money stayed whole.** `solvency()` returned held $36.70, owed $36.70, true, and before the close the prize pot held $12.25, not yet paid to any draw.
- A stall was on the list of things to test. Season 14 was not set up as that test: its crowd wallet ran out of test ETH, and the game's stall rules did the rest.
- **The game was closed on 4 December at 08:16** ([transaction](https://sepolia.basescan.org/tx/0xd9b2ec8f64f62f408455085764089916e9ad3465bf43e1bf5d4e8c034255881a)). `closeStalledGame()`, which anyone may call once no draw has completed for `STALL_TIMEOUT` (2 hours), ended the game. The open draw had no tickets, so nothing was refunded. It shared the $12.25 left in the pot among the 364 paid tickets of the five resolved draws, $0.033643 a ticket, and the $0.000346 left over by rounding went to the beneficiary. After it, `prizePot()` read 0 and `solvency()` returned held $36.70, owed $36.70, true.

### Season 15: the declining crowd again, 3 to 4 December

The same settings as season 14, deployed fresh after it stopped, with every wallet funded for the whole season first.

| Draw | Draw time (UK) | ETH price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 19:50 | $1,570.51 | 81 | 0 | $2.92 | $0.036 |
| 2 | 20:20 | $1,600.01 | 76 | 0 | $3.10 | $0.041 |
| 3 | 20:50 | $1,610.34 | 72 | 0 | $3.34 | $0.046 |
| 4 | 21:20 | $1,624.98 | 68 | 2 | $3.58 | $0.053 |
| 5 | 21:50 | $1,634.36 | 63 | 2 | $3.78 | $0.060 |
| 6 | 22:20 | $1,640.49 | 59 | 2 | $4.05 | $0.069 |
| 7 | 22:50 | $1,635.24 | 55 | 2 | $4.35 | $0.079 |
| 8 | 23:20 | $1,618.79 | 51 | 2 | $4.68 | $0.092 |
| 9 | 23:50 | $1,614.58 | 47 | 2 | $5.07 | $0.108 |
| 10 | 00:20 | $1,614.25 | 42 | 2 | $5.48 | $0.130 |
| 11 | 00:50 | $1,611.97 | 38 | 2 | $6.21 | $0.163 |
| 12, last | 01:20 | $1,610.32 | 34 | 2 | $8.32 | $0.245 |

- **Draw 1 was the opening share, draws 2 to 11 were sized by SeasonArc's arc and draw 12 by the closing rule.** The field fell from 81 paid tickets to 34, and the prize per paid ticket rose from $0.036 to $0.245. The closing draw paid $8.32, the whole pot, and `prizePot()` read 0 afterwards.
- **Money in and out.** 686 paid tickets (18 free) took $68.60: $54.88 to players (80%) and $13.72 to the treasury. `solvency()` returned held $68.60, owed $68.60, true.
- The play page's draws table, which shows each tier's pool, winners and prize each, the total paid and what SeasonArc sized the draw at, matched these figures.

### What these five seasons showed

- **Three crowd shapes, one rule.** A flat field (11), a growing one (13) and a shrinking one (15) were each sized by the same SeasonArc copy under the same rules, and each closed with the pot at 0 and the books balanced (held equal to owed).
- **A refund and a late settlement did not break a season.** A draw below the smallest field was refunded and rerun (12), and settlements 1 hour 35 minutes (13) and 3 hours 16 minutes (14) late changed nothing but the timing.
- **A game that loses its crowd stops, with the money accounted for.** Season 14 shows the stall rules: below the smallest field a draw is cancelled and refunded, an hour after the last completed draw buying stops, and a stall close shares what is left in the pot among the paid tickets of the resolved draws (season 14, closed on 4 December).
- **The model reproduced the contract's prizes.** The Python model gave the contract's prize per winner in every draw checked (6 + 12 + 12 + 5 + 12, plus the cancelled draws).
- Each was one run with a scripted crowd; the direction is clear and the figures are one run each.

### Snags met, for anyone repeating this

- **Fund every wallet for the whole season before it starts.** Season 14's crowd wallet ran out of test ETH after draw 5 (a buy cost about 0.000003 ETH on Base Sepolia, most of it the layer 1 data fee), and the season could not be finished. Season 15 was funded first.
- **Keep the keeper script running.** It settled draws 1 hour 35 minutes and 3 hours 16 minutes late in seasons 13 and 14 after it stopped; the game waited each time. A gap longer than `STALL_TIMEOUT` lets anyone close the game, as the 3 hours 16 minutes in season 14 did from 16:00.

## Season 16: a choppy crowd, 4 December 2026

One more game from the same 0.4.2 source, to see what a crowd that swings every draw does to the prizes. Its deployed code matches season 15's byte for byte apart from the settings fixed at deployment, and it links the same SeasonArc copy ([`0xDaD8...4Cb1`](https://sepolia.basescan.org/address/0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1)).

| Game | Test token | Draws | Ticket | Crowd |
|---|---|---|---|---|
| [`0xA904...2EE2`](https://sepolia.basescan.org/address/0xA904Bd3058B61B73cAF1a0eD1a5749798ff82EE2) ([deploy](https://sepolia.basescan.org/tx/0xc148e801c6b27640cadd0b77d4d66ccb14f828493837b92f9f6cf9a855e6b11f), 4,997,893 gas) | Circle's test USDC | 12 | $0.10 | 120, 40, 200, 60, 240, 80, 180, 40, 220, 50, 160, 100 scripted tickets |

Draws 30 minutes apart, the smallest field 34, picks closing 5 minutes before a draw, a 50% opening, a 20% treasury share and a 10% reseed, as in seasons 11 to 15. Up to 3 tickets a wallet a draw, and no free tickets (`FREE_MAX` 0, `FREE_FROM` 0). The crowd was 120 scripted wallets, each holding 0.0001 test ETH and $2 of test USDC, each ticket a random prediction within 40 cents of the latest feed price. Draw 2 had 2 tickets from another wallet as well. A keeper wallet settled each draw and credited the winners with `script/Settle.s.sol`; the CRE workflow was not used.

Every figure below was read from the contract on 6 December 2026, on the same terms as seasons 11 to 15. Feeding the paid tickets of each draw to the Python model in `sim/bulls.py` gave the same prize per winner as the contract, in every tier of every draw.

| Draw | Draw time (UK) | ETH price | Paid | Free | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|
| 1 | 12:00 | $1,566.25 | 120 | 0 | $4.32 | $0.036 |
| 2 | 12:30 | $1,586.83 | 42 | 0 | $1.73 | $0.041 |
| 3 | 13:00 | $1,575.78 | 200 | 0 | $9.26 | $0.046 |
| 4 | 13:30 | $1,588.68 | 60 | 0 | $3.22 | $0.054 |
| 5 | 14:00 | $1,582.04 | 240 | 0 | $14.21 | $0.059 |
| 6 | 14:30 | $1,582.68 | 80 | 0 | $5.51 | $0.069 |
| 7 | 15:00 | $1,561.24 | 180 | 0 | $13.63 | $0.076 |
| 8 | 15:30 | $1,549.47 | 40 | 0 | $3.97 | $0.099 |
| 9 | 16:00 | $1,553.95 | 220 | 0 | $21.99 | $0.100 |
| 10 | 16:30 | $1,555.66 | 50 | 0 | $6.66 | $0.133 |
| 11 | 17:00 | $1,551.04 | 160 | 0 | $18.78 | $0.117 |
| 12, last | 17:30 | $1,548.73 | 100 | 0 | $16.07 | $0.161 |

- **The prize per paid ticket rose in every draw but one**, from $0.036 to $0.161; draw 11 paid $0.117 after draw 10's $0.133.
- **Each draw's total followed the crowd**, from $1.73 in a 42-ticket draw to $21.99 in a 220-ticket one. That comes from how BullsTF calls SeasonArc, not from SeasonArc: the game hands it the last draw's payment scaled by this draw's field against the last one, so a quiet draw after a busy one is sized from a smaller figure, and the next busy draw from a bigger one.
- **Money in and out.** 1,492 paid tickets took $149.20: $119.36 to players (80%) and $29.84 to the treasury. The closing draw paid out the whole pot, and `prizePot()` read 0 afterwards. `solvency()` returned held $149.20, owed $149.20, true.
- One run with a scripted crowd, and an extreme one: draw-to-draw swings of up to 5.5 times.

## Season 17: 0.5.0 with sealed picks, 11 December 2026

The first season of 0.5.0, where every pick is sealed when it is bought and opened after picks close. Built from the 0.5.0 source in this repository; the only difference from the code as released is the winner-share ceiling, which read a tenth in this build and reads a quarter since (season 18). It links the same SeasonArc copy ([`0xDaD8...4Cb1`](https://sepolia.basescan.org/address/0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1)).

| Game | Receiver (not used) | Test token | Draws | Ticket |
|---|---|---|---|---|
| [`0xceBc...7aF0`](https://sepolia.basescan.org/address/0xceBc437Cb101772D472A228C55C70D9C28c87aF0) ([deploy](https://sepolia.basescan.org/tx/0x229ed82ab080659f7fe6dc7a0c77662b56ab6aea2db3b53b79d8f80fdc024bf2), 5,249,735 gas) | [`0xed43...5249`](https://sepolia.basescan.org/address/0xed43Ab71F4838Bbb6366683c37a188959c175249) | tUSDC ([`0x0966...A7cC`](https://sepolia.basescan.org/address/0x0966A4500b5379253874B84CE1310e10089EA7cC)) | 24 | $0.10 |

Draws 30 minutes apart, picks closing 5 minutes before a draw, a 10-minute opening wait, the smallest field 34, a 50% opening, a 20% treasury share, a 10% reseed and a tenth of the paid tickets winning (1%, 3% and 6%). Up to 200 tickets a wallet, and a free ticket with each paid buy from a wallet's fourth draw played (`FREE_FROM` 3, `FREE_MAX` 20, `FREE_STEP` 0). A crowd wallet topped each draw up to 34 paid tickets plus 4 more a draw, each a random prediction within 40 cents of the latest feed price, sealed with a real drand time lock by `script/opener/lock.mjs`. Once picks closed, a keeper wallet opened every sealed ticket from its lock with `script/opener/open.mjs`; on every third draw the crowd opened its own tickets first. The keeper then settled each draw and credited the winners with `script/Settle.s.sol`; the CRE workflow was not used. 16 paid tickets came from other wallets, bought on the play page.

Five draws ran a test:

- **Draw 11, the opening button.** The keeper was paused, and the play page's "Open everyone's sealed tickets" button opened all 97 tickets from their locks in the browser.
- **Draw 12, few opened.** Only 4 of 98 tickets were opened. The draw waited the full opening wait, then settled on the 4: the tier lines are drawn on the paid field, so 4 of its 7 winner places filled ([1, 2, 1] of [1, 2, 4]) and the bottom tier's unfilled money went back to the pot.
- **Draw 14, nothing opened.** Refunded, and run again under the same number.
- **Draw 16, a small field.** 20 paid tickets, under the 34 minimum. Refunded, and run again.
- **Draw 24, the last, few opened.** Only 4 of 146 tickets were opened, so the short tiers' money was shared over every paid ticket of the season (below).

Every figure below was read from the contract on 12 December 2026. Feeding each draw's paid tickets and the number opened to the Python model in `sim/bulls.py` gave the same prize per winner as the contract in every tier of all 26 draws, refunded ones included, and the same sweep rate, rounding left to the beneficiary and treasury total, to the unit.

| Draw | Draw time (UK) | ETH price | Paid | Free | Opened | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|---|
| 1 | 09:11 | $1,441.21 | 35 | 0 | 35 | $1.26 | $0.036 |
| 2 | 09:41 | $1,446.20 | 41 | 0 | 41 | $1.57 | $0.038 |
| 3 | 10:11 | $1,458.67 | 42 | 0 | 42 | $1.71 | $0.041 |
| 4 | 10:41 | $1,456.09 | 46 | 20 | 66 | $1.99 | $0.043 |
| 5 | 11:11 | $1,461.02 | 50 | 20 | 70 | $2.29 | $0.046 |
| 6 | 11:41 | $1,457.73 | 56 | 20 | 76 | $2.72 | $0.049 |
| 7 | 12:11 | $1,454.91 | 58 | 20 | 78 | $2.99 | $0.052 |
| 8 | 12:41 | $1,448.28 | 65 | 20 | 85 | $3.55 | $0.055 |
| 9 | 13:11 | $1,452.83 | 66 | 20 | 86 | $3.81 | $0.058 |
| 10 | 13:41 | $1,445.74 | 70 | 20 | 90 | $4.28 | $0.061 |
| 11 | 14:11 | $1,440.82 | 76 | 21 | 97 | $4.90 | $0.065 |
| 12 | 14:41 | $1,419.64 | 78 | 20 | 4 | $4.34 | $0.056 |
| 13 | 15:11 | $1,421.49 | 83 | 22 | 105 | $5.96 | $0.072 |
| 14, refunded | 15:41 | - | 87 | 21 | 0 | refunded | - |
| 14 | 16:11 | $1,438.84 | 86 | 20 | 106 | $6.51 | $0.076 |
| 15 | 16:41 | $1,437.96 | 90 | 20 | 110 | $7.17 | $0.080 |
| 16, refunded | 17:11 | - | 20 | 20 | 0 | refunded | - |
| 16 | 17:41 | $1,439.68 | 94 | 20 | 114 | $7.86 | $0.084 |
| 17 | 18:11 | $1,442.53 | 98 | 20 | 118 | $8.59 | $0.088 |
| 18 | 18:41 | $1,444.70 | 102 | 20 | 122 | $9.34 | $0.092 |
| 19 | 19:11 | $1,444.98 | 106 | 20 | 126 | $10.12 | $0.095 |
| 20 | 19:41 | $1,440.67 | 111 | 21 | 132 | $11.00 | $0.099 |
| 21 | 20:11 | $1,435.82 | 114 | 20 | 134 | $11.70 | $0.103 |
| 22 | 20:41 | $1,438.41 | 118 | 20 | 138 | $12.47 | $0.106 |
| 23 | 21:11 | $1,445.10 | 66 | 20 | 86 | $8.29 | $0.126 |
| 24, last | 21:41 | $1,443.69 | 126 | 20 | 4 | $15.75 | $0.125 |

- **The prize per paid ticket rose from $0.036 in draw 1 to $0.125 in the last**, with two dips: draw 12, where only 4 tickets were opened and the bottom tier's money went back to the pot, and the last draw, just under draw 23's $0.126. The last draw's figure includes the sweep, paid to every ticket of the season.
- **The last draw's sweep.** With 126 paid tickets, 12 places were to win (1, 4 and 7). The 4 opened tickets filled the top place ($6.30) and 3 of the 4 middle places ($1.40 each). The 8 empty places held $5.248473, shared over the season's 1,877 paid tickets in draws that ran: $0.002796 a ticket ($5.248092), with $0.000381 of rounding to the beneficiary. The crowd wallet's `claimSweep` took $5.203356, exactly 1,861 tickets at that rate ([transaction](https://sepolia.basescan.org/tx/0xdf400683667dbd6abd0a6a65ed4adeac759b93321a5406a427150e4a68330d7b)).
- **Money in and out.** 1,877 paid tickets in draws that ran took $187.70: $150.16 to players (80%), the sweep included, and $37.54 to the treasury. The 107 paid tickets of the two refunded draws were refunded in full. After the last draw `prizePot()` read 0, and `solvency()` returned held $193.196644, owed $193.196644, true.
- **Gas.** A sealed buy cost about 192,000 gas a ticket, and opening about 24,000 a ticket (126 tickets in one 3,076,058-gas batch).

### Snags met, for anyone repeating this

- The ETH / USD feed sometimes published its first round after a draw's time up to about 15 minutes late, so those draws settled late. A draw can only settle on that round.
- The opener first stopped on the public node's limit of 25 requests a second (draws 1 and 3). It now spaces its requests and retries a refused one, and ran without a stop after that change.
- The play page first offered "Open my sealed tickets" before picks closed, which would show a pick to everyone; a buyer opened one that way in draw 8. The button now shows only after picks close.
- In draw 23 the late settle of draw 22 left the crowd 3 minutes to buy, and it bought 66 of the 122 tickets it meant to. The draw ran normally.

## Season 18: a quarter of the tickets winning, and a stalled game closed, 12 December 2026

The same 0.5.0 source as released, set so a quarter of the paid tickets win, to run that setting on chain and then close the game as stalled. Its deployed code matches season 17's apart from the winner-share ceiling and the settings fixed at deployment, and it links the same SeasonArc copy.

| Game | Receiver (not used) | Test token | Draws | Ticket |
|---|---|---|---|---|
| [`0x59bd...D7eC`](https://sepolia.basescan.org/address/0x59bd22450336b807f0086a7500583C10247Ed7eC) ([deploy](https://sepolia.basescan.org/tx/0x7e9f573db4315b7dc657e2047e5d99fb672f5fae610e2677c48474ed03fcc45c), 5,249,735 gas) | [`0xF16a...6402`](https://sepolia.basescan.org/address/0xF16a6b08a8f101E3993F3D81A1b0d81F7e506402) | tUSDC ([`0x0966...A7cC`](https://sepolia.basescan.org/address/0x0966A4500b5379253874B84CE1310e10089EA7cC)) | 8 | $0.10 |

Settings as in season 17, except: 8 draws; the closest 1%, the next 3% and the next 21% winning (`T3_WIN_BPS` 2,100), so a quarter of the paid tickets; a stall timeout of 95 minutes, just over the contract's minimum at a 30-minute draw interval (it must be longer than three intervals, so 90 minutes); and sales stopping 60 minutes after the last completed draw. The same crowd wallet, sealed buys, opener and keeper as season 17. The keeper settled and credited draws 1 to 6 and was then stopped, leaving draw 7 open.

Every figure below was read from the contract on 12 December 2026. Feeding each draw's paid tickets to the Python model in `sim/bulls.py`, then its stall close, gave the same prize per winner as the contract in every tier of draws 1 to 6, and the same refund, sweep rate, rounding left to the beneficiary and treasury total, to the unit.

| Draw | Draw time (UK) | ETH price | Paid | Free | Winners (top, middle, bottom) | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|---|
| 1 | 06:32 | $1,460.60 | 34 | 0 | 1, 1, 6 | $1.22 | $0.036 |
| 2 | 07:02 | $1,462.79 | 38 | 0 | 1, 1, 7 | $1.66 | $0.044 |
| 3 | 08:02 | $1,459.20 | 42 | 0 | 1, 1, 8 | $2.21 | $0.053 |
| 4 | 08:32 | $1,460.11 | 46 | 20 | 1, 1, 9 | $2.91 | $0.063 |
| 5 | 09:32 | $1,462.46 | 50 | 20 | 1, 1, 10 | $3.78 | $0.076 |
| 6 | 10:02 | $1,460.50 | 54 | 20 | 1, 1, 11 | $4.82 | $0.089 |
| 7, stalled | 11:02 | - | 58 | 20 | - | refunded | - |

- **A quarter of the paid tickets won** in every draw that ran: 8 of 34 in draw 1 (1, 1 and 6) up to 13 of 54 in draw 6 (1, 1 and 11). The draw's prize money is sized the same way at any winner share; a larger share spreads the bottom tier over more tickets, so each bottom-tier winner got $0.05 to $0.11 here.
- **The prize per paid ticket rose in every draw**, from $0.036 to $0.089, faster than in season 17 because the pot is spread over 8 draws, not 24.
- **The stall close.** A close tried at 11:55, after 95 minutes without a completed draw, was refused (`StillSettleable`): draw 7 held 58 paid tickets, enough to run, so it had its own 95 minutes from its draw time. The crowd wallet closed the game at 12:39 ([transaction](https://sepolia.basescan.org/tx/0x53ba8fb1e1dce379316759d6b3acba6a7f2270a6654282885eac2d32b1e489fa), 155,046 gas). Draw 7's 58 paid tickets were refunded in full ($5.80), and the $4.519313 left in the pot was shared over the 264 paid tickets of draws 1 to 6: $0.017118 a ticket ($4.519152), with $0.000161 of rounding to the beneficiary. The crowd wallet, which held all 264, took the whole share with `claimSweep` ([transaction](https://sepolia.basescan.org/tx/0x30d23e60b8865c8c3be69e471e564835dc63ac45109e4903fc4b2e8257015ff2)).
- **Money in and out.** 264 paid tickets in draws that ran took $26.40: $21.12 to players (80%), $16.60 in prizes and $4.52 in the stall share, and $5.28 to the treasury. After the close `prizePot()` read 0, and `solvency()` returned held $32.20, owed $32.20, true.

### Snags met, for anyone repeating this

- The feed's late rounds pushed three draws back half an hour: when a draw settled too late to leave the next one its 10-minute buying window, the next draw moved to the following slot (draws 3, 5 and 7). This is the rule doing its job, and it made the season about 1 hour 30 minutes longer than planned.
- The CRE workflow was planned for draws 4 to 6 and not used: its CLI needed a fresh sign-in, so the keeper settled them.

## Season 19: every draw settled by the CRE workflow, 13 December 2026

The 0.5.0 source as released, at season 17's settings, with every draw settled and credited by the CRE workflow in `cre/` running in Chainlink's CRE simulator (CLI v1.40.0) with `--broadcast`. Its deployed code matches season 18's apart from the settings fixed at deployment, and it links the same SeasonArc copy. The receiver's forwarder is the simulator's mock forwarder, [`0x8230...f3e5`](https://sepolia.basescan.org/address/0x82300bd7c3958625581cc2F77bC6464dcEcDF3e5), which passes the workflow's reports on with stand-in metadata, so the receiver pins no workflow id or owner.

| Game | Receiver | Test token | Draws | Ticket |
|---|---|---|---|---|
| [`0xCC6F...e0c9`](https://sepolia.basescan.org/address/0xCC6FFf338B2a017F631DA4e6c1CAB8bEDcAFe0c9) ([deploy](https://sepolia.basescan.org/tx/0xa0f396229d3b22837642c9e26eeba8bedc1143c3b3783549f6be99db60f9c74d), 5,249,735 gas) | [`0xf4c0...8Cdc`](https://sepolia.basescan.org/address/0xf4c0f77266d5d9F674e610d750Bc44c8275b8Cdc) | tUSDC ([`0x0966...A7cC`](https://sepolia.basescan.org/address/0x0966A4500b5379253874B84CE1310e10089EA7cC)) | 6 | $0.10 |

Settings as in season 17, with 6 draws and a tenth of the paid tickets winning. The same crowd wallet, sealed buys and opener as seasons 17 and 18; the keeper wallet only opened sealed tickets. The workflow ran every 3 minutes from a CRE wallet, read what was due from the receiver, and sent one report a run. 6 paid tickets came from other wallets, bought on the play page.

Every figure below was read from the contract on 13 December 2026. Feeding each draw's paid tickets to the Python model in `sim/bulls.py` gave the same prize per winner as the contract in every tier of all 6 draws, and the same treasury total, to the unit.

| Draw | Draw time (UK) | ETH price | Paid | Free | Winners (top, middle, bottom) | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|---|
| 1 | 08:40 | $1,484.82 | 37 | 0 | 1, 1, 1 | $1.33 | $0.036 |
| 2 | 09:40 | $1,487.71 | 41 | 0 | 1, 1, 2 | $1.92 | $0.047 |
| 3 | 10:10 | $1,481.45 | 42 | 0 | 1, 1, 2 | $2.56 | $0.061 |
| 4 | 10:40 | $1,473.78 | 46 | 20 | 1, 1, 2 | $3.60 | $0.078 |
| 5 | 11:40 | $1,472.24 | 50 | 20 | 1, 1, 3 | $4.94 | $0.099 |
| 6, last | 12:10 | $1,471.24 | 54 | 20 | 1, 1, 3 | $7.25 | $0.134 |

- **12 reports, each a settle or a credit.** Each draw took one settle report, sent once the feed had a round at or after the draw's time, and one credit report a run later. Settle reports used 478,844 to 622,608 gas, and credit reports 742,261 to 1,226,204, growing with the number of tickets to look through ([first settle](https://sepolia.basescan.org/tx/0xe8539909e4cabc9c4b8d52f6c352c8011eb3b313ae3ea2cda1fff48313bf7146), [last credit](https://sepolia.basescan.org/tx/0x5ab00ed4efdc1c4706f680fed777fa52665d3fbb0b27e5bbeb80dee4e8f50a66)). Before a round existed, the workflow reported that it was waiting and sent nothing. After the last credit, the receiver's credit cursor stood past the last ticket (331 of 330) and it reported nothing due.
- **The prize per paid ticket rose in every draw**, from $0.036 to $0.134.
- **Money in and out.** 270 paid tickets took $27.00: $21.60 to players (80%) and $5.40 to the treasury. After the last draw `prizePot()` read 0, and `solvency()` returned held $27.00, owed $27.00, true.

### Snags met, for anyone repeating this

- One run of the simulator stopped on an HTTP 520 from the CRE service while checking the sign-in, and the next run went on normally. The simulator needs a fresh `cre login` in a new workspace.
- The feed's late rounds moved draws 2 and 5 back half an hour, as in season 18.

## Season 20: BullsBTCtf on Arbitrum Sepolia, 14 December 2026

The 0.5.0 source as released, with BullsBTCtf's settings (`btcArbitrum` in `script/BullsSettings.sol`: BTC/USD, one-dollar steps, predictions up to $100,000,000) on Arbitrum Sepolia (chain 421614), to run the second shipped variant on a second chain. Arbitrum Sepolia's BTC/USD feed ([`0x56a4...8e69`](https://sepolia.arbiscan.io/address/0x56a43EB56Da12C0dc1D972ACb089c06a5dEF8e69)) published a round every 2 minutes during the season. The network has no sequencer uptime feed, so the sequencer check was off; the fork test covers Arbitrum One's. Deploying placed SeasonArc at the same address as on Base Sepolia, [`0xDaD8...4Cb1`](https://sepolia.arbiscan.io/address/0xDaD8C9Fa842f77151713FD4a8C7BD52330c14Cb1), with the same code (fingerprint `0x8e11285b...89c7` on both chains).

| Game | Test token | Draws | Ticket |
|---|---|---|---|
| [`0x22ca...6B24`](https://sepolia.arbiscan.io/address/0x22cad74370Bc83A9228AeFd5f60076B0214A6B24) ([deploy](https://sepolia.arbiscan.io/tx/0x542484ca08239b5b7d6d101243b204ce6cfd8555e3972cd1911dc8daf064867d), 5,472,888 gas) | tUSDC ([`0xed43...5249`](https://sepolia.arbiscan.io/address/0xed43Ab71F4838Bbb6366683c37a188959c175249)) | 12 | $0.10 |

Draws 30 minutes apart, picks closing 5 minutes before a draw, a 10-minute opening wait, the smallest field 34, a tenth of the paid tickets winning, and free tickets from a wallet's fourth draw. A crowd wallet topped each draw up to a set shape, rising from 34 paid tickets to 78 at draw 6 and falling back to 34 at draw 12, each a sealed random prediction within $40 of the latest feed price. The keeper wallet opened the sealed tickets with `script/opener`, settled and credited with `script/Settle.s.sol`; on every third draw the crowd opened its own first.

Every figure below was read from the contract on 14 December 2026. Feeding each draw's paid tickets to the Python model in `sim/bulls.py` gave the same prize per winner as the contract in every tier of all 12 draws, and the same treasury total, to the unit.

| Draw | Draw time (UK) | BTC price (test feed) | Paid | Free | Winners (top, middle, bottom) | Paid out | Per paid ticket |
|---|---|---|---|---|---|---|---|
| 1 | 11:26 | $46,905.37 | 34 | 0 | 1, 1, 1 | $1.22 | $0.036 |
| 2 | 11:56 | $46,926.02 | 43 | 0 | 1, 1, 2 | $1.75 | $0.041 |
| 3 | 12:26 | $46,825.56 | 52 | 0 | 1, 1, 3 | $2.39 | $0.046 |
| 4 | 12:56 | $46,796.02 | 60 | 20 | 1, 1, 4 | $3.11 | $0.052 |
| 5 | 13:26 | $46,884.50 | 69 | 20 | 1, 1, 4 | $4.01 | $0.058 |
| 6 | 13:56 | $46,906.47 | 78 | 20 | 1, 2, 4 | $5.07 | $0.065 |
| 7 | 14:26 | $46,787.32 | 71 | 20 | 1, 1, 5 | $5.18 | $0.073 |
| 8 | 14:56 | $46,722.57 | 63 | 20 | 1, 1, 4 | $5.21 | $0.083 |
| 9 | 15:26 | $47,169.89 | 56 | 20 | 1, 1, 3 | $5.33 | $0.095 |
| 10 | 15:56 | $46,914.77 | 49 | 20 | 1, 1, 2 | $5.51 | $0.112 |
| 11 | 16:26 | $46,918.95 | 41 | 20 | 1, 1, 2 | $5.76 | $0.140 |
| 12, last | 16:56 | $46,760.69 | 34 | 20 | 1, 1, 1 | $7.44 | $0.219 |

- **Every draw ran on time.** Each settled 1 to 4 minutes after its draw time, so none was moved to a later slot. On Base Sepolia, where the ETH/USD feed's rounds often came 10 to 20 minutes after a draw's time, two or three draws a season moved.
- **The prize per paid ticket rose in every draw**, from $0.036 to $0.219, while the crowd rose and fell. Each draw's total followed the crowd up to draw 6 and kept rising after it, more slowly, as the pot was spread over fewer draws.
- **Money in and out.** 650 paid tickets took $65.00: $52.00 to players (80%) and $13.00 to the treasury. After the last draw `prizePot()` read 0, and `solvency()` returned held $65.00, owed $65.00, true.
- **Gas.** A sealed buy averaged about 200,000 gas and opening about 26,500 a ticket, against about 195,000 and 25,500 to 29,000 on Base Sepolia. In test ETH the whole season cost the crowd 0.0028 and the keeper 0.0006, deploy included. Arbitrum's gas includes the cost of posting each transaction's data to Ethereum, which a sealed buy's 641-byte lock adds to; test-network prices are no guide to mainnet costs on either chain.

### Snags met, for anyone repeating this

- Test ETH for Arbitrum Sepolia came from a Sepolia faucet to the keeper wallet, then through Arbitrum's bridge (its Inbox contract on Sepolia, `depositEth`), which took about 10 minutes.
