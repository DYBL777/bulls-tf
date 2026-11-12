# SPDX-License-Identifier: MIT
"""
Line-for-line Python port of SeasonArc.sol (dybl-primitives/sizing/season-arc, linked unedited
by BullsTF). Integer arithmetic throughout, floor division where the Solidity divides. The
season trace test (test/Season.t.sol) checks it against the compiled library through every draw
of every traced season.

Bind values match the Solidity enum: OPENING=0, ARC=1, SUSTAINED=2, POT=3, CLOSING=4.
"""

BPS = 10_000
G_MIN = 10_000
G_MAX = 1_000_000
ITERS = 48

OPENING, ARC, SUSTAINED, POT, CLOSING = range(5)
BIND_NAMES = ["OPENING", "ARC", "SUSTAINED", "POT", "CLOSING"]


class BadReturnShare(Exception):
    pass


class OpeningShareTooLarge(Exception):
    pass


def _leftover(pot, last_paid, draws_left, income, return_bps, g):
    p = pot
    pay = last_paid
    for k in range(draws_left):
        if k > 0:
            p += income
        pay = (pay * g) // BPS
        if pay >= p:
            return 0
        p -= pay
        if k + 1 < draws_left:
            p += (pay * return_bps) // BPS
    return p


def _solve(pot, last_paid, draws_left, income, return_bps):
    lo, hi = G_MIN, G_MAX
    for _ in range(ITERS):
        mid = (lo + hi) // 2
        if _leftover(pot, last_paid, draws_left, income, return_bps, mid) > 0:
            lo = mid
        else:
            hi = mid
        if hi - lo <= 1:
            break
    return lo


def _max_sustainable(pot, draws_left, income, return_bps):
    spend = BPS - return_bps
    first = ((BPS * pot) - 1) // BPS
    last = ((BPS * (pot + (draws_left - 1) * income)) - 1) // (BPS + (draws_left - 1) * spend)
    cand = first if first < last else last
    if cand == 0:
        return 0
    if _leftover(pot, cand, draws_left, income, return_bps, G_MIN) > 0:
        return cand
    lo = cand - draws_left - 2 if cand > draws_left + 2 else 0
    hi = cand
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if mid > 0 and _leftover(pot, mid, draws_left, income, return_bps, G_MIN) > 0:
            lo = mid
        else:
            hi = mid
    if lo == 0:
        return 0
    return lo if _leftover(pot, lo, draws_left, income, return_bps, G_MIN) > 0 else 0


def size(pot, last_paid, draws_left, income, return_bps, opening_bps):
    """Returns (amount, bind). Raises on the two input errors, as the library reverts."""
    if return_bps >= BPS:
        raise BadReturnShare()
    if opening_bps > BPS:
        raise OpeningShareTooLarge()
    if draws_left == 0:
        return 0, POT
    if draws_left == 1:
        return pot, CLOSING
    if pot == 0:
        return 0, POT
    if last_paid == 0:
        return (pot * opening_bps) // BPS, OPENING
    g = _solve(pot, last_paid, draws_left, income, return_bps)
    amount = (last_paid * g) // BPS
    if g == G_MIN:
        if _leftover(pot, last_paid, draws_left, income, return_bps, G_MIN) > 0:
            return amount, ARC
        return _max_sustainable(pot, draws_left, income, return_bps), SUSTAINED
    return amount, ARC
