# SPDX-License-Identifier: MIT
"""
A model of BullsTF's money, rule for rule. Python integers are unbounded, so every figure here
is exact, and floor division stands where the contract divides. test/Season.t.sol replays the
traces written by traces.py on the compiled contract and requires every figure to match to the
unit, so a disagreement between this file and src/BullsTF.sol on any path the traces cover fails
the suite.

What it models: the ticket price, the treasury escrow, sizing by SeasonArc, the tier split,
per-head division, sealed tickets left unopened (a tier that fills short returns its money to the
pot, or in the closing draw is swept over every paid ticket of the season), cancelled draws, the closing draw,
the stall close and its per-ticket sweep. What it does not model: who wins, or free tickets. Prize
money depends on the paid field and on how many tickets were opened, not on where anyone
predicted, so a draw's winner counts and prize per head are fixed before its price is known; a
free ticket brings no money and is not counted for sizing or winner numbers. A free ticket can be
opened and win, and is counted here as an opened ticket like any other.
"""
import os
import sys
from dataclasses import dataclass, field

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import seasonarc as sa  # noqa: E402

BPS = 10_000
U = 10 ** 6


@dataclass
class Settings:
    ticket: int = 10 * U
    draws: int = 30
    opening_bps: int = 5_000
    min_field: int = 100
    treasury_bps: int = 2_000
    reseed_bps: int = 1_000
    t1_prize_bps: int = 3_600
    t2_prize_bps: int = 3_200
    t1_win_bps: int = 100
    t2_win_bps: int = 300
    t3_win_bps: int = 600


SHIPPED = Settings()


def ceil_div(a, b):
    return (a + b - 1) // b


def winner_counts(s, n):
    """Rounded down, at least one winner a tier (the contract's winnerCounts)."""
    k1 = max(n * s.t1_win_bps // BPS, 1)
    k2 = max(n * (s.t1_win_bps + s.t2_win_bps) // BPS, k1 + 1)
    k3 = max(n * (s.t1_win_bps + s.t2_win_bps + s.t3_win_bps) // BPS, k2 + 1)
    return [k1, k2 - k1, k3 - k2]


def filled(s, n, opened):
    """Winners found per tier when `opened` tickets were opened (the contract's _filled): the
    lines are counted on the paid field, and only opened tickets can stand inside them."""
    c = winner_counts(s, n)
    f, cum, prev = [], 0, 0
    for i in range(3):
        cum += c[i]
        upto = min(cum, opened)
        f.append(upto - prev)
        prev = upto
    return f


@dataclass
class Game:
    s: Settings = field(default_factory=Settings)
    draw: int = 1
    pot: int = 0
    escrow: int = 0
    open_paid: int = 0
    treasury: int = 0
    prizes_owed: int = 0
    refunds_owed: int = 0
    beneficiary_owed: int = 0
    last_paid: int = 0
    last_field: int = 0
    sold: int = 0                 # tickets in draws that resolved
    played: dict = field(default_factory=dict)   # wallet -> epochs bought into that resolved
    open_wallets: list = field(default_factory=list)
    open_opened: int = 0          # tickets in the open draw whose pick is known by settlement
    ended: bool = False
    sweep_rate: int = 0
    sweep_pool: int = 0

    def buy(self, wallet, opened=True):
        """A paid ticket; `opened` False leaves it sealed through settlement."""
        price = self.s.ticket
        slice_ = price * self.s.treasury_bps // BPS
        self.escrow += slice_
        self.pot += price - slice_
        self.open_paid += price
        self.open_wallets.append(wallet)
        self.open_opened += 1 if opened else 0
        return price

    def _refund_open(self):
        paid = self.open_paid
        self.pot -= paid - self.escrow
        self.escrow = 0
        self.open_paid = 0
        self.refunds_owed += paid
        self.open_wallets = []
        self.open_opened = 0
        return paid

    def settle(self):
        """Settles the open draw. Returns a row of what happened."""
        s = self.s
        n = len(self.open_wallets)
        if n < s.min_field:
            refunded = self._refund_open()
            return dict(status="cancelled", n=n, refunded=refunded)
        if self.open_opened == 0:
            refunded = self._refund_open()
            return dict(status="cancelled", n=n, refunded=refunded, why="nothing opened")
        income = n * s.ticket * (BPS - s.treasury_bps) // BPS
        anchor = self.last_paid
        if anchor > 0 and self.last_field > 0:
            anchor = anchor * n // self.last_field
            if anchor == 0:
                anchor = 1
        closing = self.draw >= s.draws
        amount, bind = sa.size(self.pot, anchor, s.draws - self.draw + 1, income, s.reseed_bps, s.opening_bps)
        if amount == 0 and not closing:
            refunded = self._refund_open()
            return dict(status="cancelled", n=n, refunded=refunded)
        self.last_paid = amount
        self.last_field = n
        base = BPS - s.reseed_bps if closing else BPS
        reseed = 0 if closing else amount * s.reseed_bps // BPS
        pools = [amount * s.t1_prize_bps // base, amount * s.t2_prize_bps // base]
        pools.append(amount - reseed - pools[0] - pools[1])
        counts = winner_counts(s, n)
        heads = [pools[i] // counts[i] for i in range(3)]
        owed = sum(heads[i] * counts[i] for i in range(3))
        pot_before = self.pot
        self.pot -= owed
        self.prizes_owed += owed
        # resolve: tiers that fill short. Before the last draw their money returns to the pot; in
        # the last it is shared over every paid ticket of the season as a sweep (the stall close's
        # claim), the winners found keep their tier's prize, and only rounding is left.
        found = filled(s, n, self.open_opened)
        unfilled = sum(heads[i] * (counts[i] - found[i]) for i in range(3))
        self.sold += n
        if unfilled > 0:
            self.prizes_owed -= unfilled
            if closing:
                self.sweep_rate = unfilled // self.sold
                self.sweep_pool = self.sweep_rate * self.sold
                unfilled -= self.sweep_pool
            self.pot += unfilled
        released = self.escrow
        self.treasury += released
        self.escrow = 0
        self.open_paid = 0
        for w in self.open_wallets:
            self.played[w] = self.played.get(w, 0) + 1
        self.open_wallets = []
        opened = self.open_opened
        self.open_opened = 0
        row = dict(status="resolved", n=n, draw=self.draw, amount=amount, bind=bind, heads=heads,
                   counts=counts, found=found, opened=opened, owed=owed - unfilled,
                   unfilled=unfilled, pot_before=pot_before, pot_after=self.pot,
                   released=released, reseed=reseed)
        if closing:
            self.beneficiary_owed += self.pot
            row["dust"] = self.pot
            self.pot = 0
            self.ended = True
        else:
            self.draw += 1
        return row

    def stall_close(self):
        refunded = self._refund_open()
        left = self.pot
        self.pot = 0
        to_beneficiary = left
        if left > 0 and self.sold > 0:
            self.sweep_rate = left // self.sold
            self.sweep_pool = self.sweep_rate * self.sold
            to_beneficiary = left - self.sweep_pool
        self.beneficiary_owed += to_beneficiary
        self.ended = True
        return dict(refunded=refunded, sweep_rate=self.sweep_rate, sweep_pool=self.sweep_pool,
                    to_beneficiary=to_beneficiary)


def run(fields, s=SHIPPED):
    """Plays a season where epoch e seats wallets 0 .. fields[e]-1. Returns (game, rows)."""
    g = Game(s=s)
    rows = []
    for n in fields:
        if g.ended:
            break
        paid = sum(g.buy(w) for w in range(n))
        row = g.settle()
        row["paid"] = paid
        rows.append(row)
    return g, rows
