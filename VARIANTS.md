# Variants

BullsTF is one contract. The price feed, the price step, the prediction range and the draw timing
are all set when it is deployed, so the same game runs on another asset or another chain with
other settings and no change to the code. These are the variants named for it.

A variant needs three things on its chain: a Chainlink feed for the asset in US dollars reporting
8 decimals, Circle's USDC (six decimals), and, on an L2, Chainlink's sequencer uptime feed (on a
chain without one, the check is off).

| Variant | Feed | Chains | Price step | Draws | Status |
|---|---|---|---|---|---|
| BullsETHtf | ETH / USD | Base; Arbitrum One, Ethereum | one cent | every 72 hours | settings and Base addresses in `script/BullsSettings.sol`; Base Sepolia demo |
| BullsBTCtf | BTC / USD | Arbitrum One; Base, Ethereum | one dollar | every 72 hours | settings and Arbitrum One addresses in `script/BullsSettings.sol` |
| BullsBNBtf | BNB / USD | Base, Arbitrum One, Ethereum | one cent | every 72 hours | settings only |
| BullsSOLtf | SOL / USD | Base, Arbitrum One, Ethereum | one cent | every 72 hours | settings only |
| BullsGOLDtf | XAU / USD | Arbitrum One, Ethereum; Base | one cent | weekly | settings only |
| BullsNVDAtf | NVDA / USD | not yet chosen | one cent | weekly | settings only |
| BullsTSLAtf | TSLA / USD | not yet chosen | one cent | weekly | settings only |
| BullsAAPLtf | AAPL / USD | not yet chosen | one cent | weekly | settings only |
| BullsSPYtf | SPY / USD | not yet chosen | one cent | weekly | settings only |
| BullsQQQtf | QQQ / USD | not yet chosen | one cent | weekly | settings only |
| BullsETHtf-1h | ETH / USD | Base, Arbitrum One | one cent | hourly, $1 ticket | settings only |
| BullsETHtf-3h | ETH / USD | Base, Arbitrum One | one cent | every 3 hours, $1 ticket | settings only |

For the stock variants Chainlink publishes several feeds per stock, on different chains and
answering different questions (the share in market hours, the share around the clock, the price of a
particular tokenized share); which feed and chain each variant reads is not yet chosen.

Every variant takes predictions up to $1,000,000 (BullsBTCtf up to $100,000,000) and keeps the
shipped money rules: 20% treasury, winners the closest 10% (a deployment may set up to 25%; see
KNOWN_ISSUES 28), and except for the agent variants a $10 ticket and 30 draws (OPERATIONS.md has
them in full). "Settings only" means the settings are in `script/BullsSettings.sol` and tested, and
the addresses are not: before a deploy, the feed is taken from Chainlink's directory for that chain
and checked to exist there. `script/Deploy.s.sol` deploys only BullsETHtf on Base, BullsBTCtf on
Arbitrum One and the Base Sepolia demo, and refuses a feed that does not report 8 decimals; a
variant needs a deploy entry of its own with the same checks. `test/Variants.t.sol` deploys every
variant on mocks and settles a draw at a price of its own size.

## Agent variants

BullsETHtf-1h and BullsETHtf-3h are paced for automated players: a draw every hour or every three
hours, a $1 ticket, 156 draws (a season of 6.5 or 19.5 days), up to ten tickets a wallet and at most
1,500 or 4,500 tickets a draw. Hourly: picks close 20 minutes before the draw and a draw keeps at
least 20 minutes of buying, which leaves the keeper 20 minutes after each slot to settle before the
next draw moves an hour; a draw with tickets still sealed waits 10 minutes of that for the keeper
to open them. Three-hourly: 30 minutes, an hour, and 90 minutes, and a 20-minute opening wait. The same timings suit
the other crypto variants. `test/Variants.t.sol` runs a whole hourly season, draw after draw.

- Wallets cost an automated player nothing, so a limit per wallet does not limit play; the ticket
  price does. The free-ticket gate is the same 11 draws played, which an hourly season reaches in
  its first half day, and a wallet's usual buy can be up to its ten tickets.
- A draw settles on the first feed update at or after its slot (KNOWN_ISSUES 5). On a quiet
  market a feed may wait for its heartbeat, its slowest regular update, which on some feeds is a
  large part of an hour. Draws shorter than an hour would need Chainlink Data Streams, which the
  game does not read.
- Picks are sealed until picks close (KNOWN_ISSUES 9), so the last buyer before the cutoff does not
  see the field. The keeper has to open every ticket between picks closing and the opening wait
  running out, 30 or 50 minutes on these paces, which at 1,500 or 4,500 tickets is a short time
  for it (KNOWN_ISSUES 26).
- The field caps are about 75% of what the keeper can credit in one draw (OPERATIONS, "Choosing a
  field cap"). A keeper sends one report a run; at a run every three minutes that is 20 an hour,
  and a credit report looks at 100 tickets, so about 2,000 tickets an hour or 6,000 every three
  hours; 1,500 and 4,500 leave room for the settle reports and a missed run. Winners can also claim
  for themselves.
- A $1 ticket suits L2s, where buying a ticket costs a small part of it in gas.

## Markets that close

Gold, stocks and ETFs trade on weekdays only. Chainlink's feeds for tokenized stocks publish
nothing while their market is closed, and do not flag holidays or trading halts. The game settles
a draw on the first feed round at or after its slot, so a slot in a closed market settles on the
first price after it opens. These variants therefore draw weekly, and the owner sets the first
slot mid-session when starting the game: for US stocks, 17:00 UTC is 12:00 or 13:00 in New York
across daylight saving, inside regular trading. A weekly season is 30 weeks, and its stall
timeout (35 days) and buying halt (14 days) are scaled from the 72-hour ones.

Chainlink 24/7 publishes weekend prices for some of these assets, taken from perpetual-futures
venues rather than the closed exchange. A variant that uses it can draw more often; its page must
then say whose price settles a weekend draw.

A stock split or other corporate action during a season moves the price far from every
prediction made before it, and the feed may pause while it happens. The draw still settles
(nearest wins), but season dates should avoid announced actions. Chainlink asks teams to contact
it before using its tokenized-stock feeds.

## Not covered without a change

- A feed reporting other than 8 decimals: the price step is counted in feed units, so it needs
  its own step and a change to the deploy script's check.
- A settlement token other than six-decimal USDC. On BNB Chain the USDC most used reports
  18 decimals, so BullsBNBtf is listed on chains with Circle's USDC.
