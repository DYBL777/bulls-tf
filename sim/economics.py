# SPDX-License-Identifier: MIT
"""
Generates every figure in ECONOMICS.md and the figure block in README.md from sim/bulls.py, the
model test/Season.t.sol holds to the contract to the unit, and from the shipped settings in
script/BullsSettings.sol (the run stops if the model's settings disagree with them). Fixed inputs
beyond the settings: the comparison opening share (alt_open), the field ranges scanned and the
crowd shapes.

    python3 sim/economics.py           rewrite ECONOMICS.md and the README block
    python3 sim/economics.py --check   exit 1 if either file differs from what this generates

Every result here is under the stated assumptions, chiefly that every ticket is of average
skill: a ticket's expected prize is its draw's prize money divided by the field. That is the
right yardstick for what the game pays the crowd as a whole and for pricing a raid by wallets
that predict no better than anyone else. It says nothing about a skilled predictor, who does
better, or an unskilled one, who does worse; that is the game.
"""
import os
import re
import sys
import textwrap

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bulls as B  # noqa: E402
import seasonarc as sa  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
U = B.U
S = B.SHIPPED
T = S.ticket
BIND = ["opening", "arc", "sustained", "pot", "closing"]


def _shipped():
    """Reads script/BullsSettings.sol, the settings the deploy script ships, so the page states
    them and the run stops if the model's settings disagree with them."""
    src = open(os.path.join(ROOT, "script", "BullsSettings.sol")).read()
    unit = {"": 1, "hours": 3_600, "days": 86_400}

    def read(block, key):
        m = re.search(r"\b" + key + r"\s*[:=]\s*([0-9_e]+)\s*(hours|days)?", block)
        assert m, f"{key} not found in script/BullsSettings.sol"
        return int(float(m.group(1).replace("_", ""))) * unit[m.group(2) or ""]

    shared = src[src.index("function shared()"):src.index("function ethBase(")]
    demo = src[src.index("function ethBaseSepoliaDemo("):src.index("function deploy(")]
    model = {"ticketPrice": S.ticket, "totalDraws": S.draws, "openingBps": S.opening_bps,
             "minField": S.min_field, "treasuryBps": S.treasury_bps, "reseedBps": S.reseed_bps,
             "t1PrizeBps": S.t1_prize_bps, "t2PrizeBps": S.t2_prize_bps, "t1WinBps": S.t1_win_bps,
             "t2WinBps": S.t2_win_bps, "t3WinBps": S.t3_win_bps, "lateFromPct": S.late_from_pct,
             "lateBelowBps": S.late_below_bps, "lateMultBps": S.late_mult_bps}
    for key, value in model.items():
        assert read(shared, key) == value, f"sim/bulls.py SHIPPED.{key} differs from BullsSettings"
    return dict(interval_h=read(shared, "drawInterval") // 3_600,
                halt_d=read(shared, "buyHaltAfter") // 86_400,
                demo_min=read(demo, "minField"), demo_per_wallet=read(demo, "maxPerWallet"))


SHIP = _shipped()


def usd(x, cents=True):
    return f"${x / U:,.2f}" if cents else f"${x / U:,.0f}"


def mult(x):
    return f"{x / T:.2f}x"


def season(fields, raid=None, s=S):
    """raid: dict(draw, wallets) of fresh one-draw wallets added at that draw."""
    g = B.Game(s=s)
    rows = []
    raid_cost = raid_back = 0
    for d, n in enumerate(fields, start=1):
        paid = sum(g.buy(w) for w in range(n))
        r = 0
        if raid and raid["draw"] == d:
            r = raid["wallets"]
            # Wallet ids far above any field, so raid wallets have never played.
            raid_cost = sum(g.buy(10_000_000 + w) for w in range(r))
        row = g.settle()
        row["paid_in"] = paid
        if r:
            raid_back = row["owed"] * r // row["n"]
        rows.append(row)
    return g, rows, raid_cost, raid_back


def flat(n):
    return [n] * S.draws


# ── Sections ─────────────────────────────────────────────────────────────────


def settings_table():
    late_from = next(d for d in range(1, S.draws + 1) if d * 100 >= S.draws * S.late_from_pct)
    late_played = max(p for p in range(S.draws) if p * B.BPS < S.draws * S.late_below_bps)
    return "\n".join([
        "| Setting | Value |",
        "|---|---|",
        f"| Ticket | {usd(T)} |",
        f"| Draws in a season | {S.draws}, one every {SHIP['interval_h']} hours |",
        f"| Treasury share of every ticket | {S.treasury_bps / 100:.0f}% |",
        f"| Draw one sized to | {S.opening_bps / 100:.0f}% of the pot |",
        f"| Reseed, every draw but the last | {S.reseed_bps / 100:.0f}% of what the draw sizes |",
        f"| Tier shares of a draw | T1 {S.t1_prize_bps / 100:.0f}%, T2 {S.t2_prize_bps / 100:.0f}%, "
        f"T3 {(B.BPS - S.reseed_bps - S.t1_prize_bps - S.t2_prize_bps) / 100:.0f}% (last draw: "
        f"{S.t1_prize_bps * 100 / (B.BPS - S.reseed_bps):.2f}%, "
        f"{S.t2_prize_bps * 100 / (B.BPS - S.reseed_bps):.2f}%, "
        f"{(B.BPS - S.reseed_bps - S.t1_prize_bps - S.t2_prize_bps) * 100 / (B.BPS - S.reseed_bps):.2f}%) |",
        f"| Winners | closest {S.t1_win_bps / 100:.0f}% T1, next {S.t2_win_bps / 100:.0f}% T2, "
        f"next {S.t3_win_bps / 100:.0f}% T3 |",
        f"| Fewest tickets a draw runs with | {S.min_field} |",
        f"| Late-entry price | {S.late_mult_bps / B.BPS:.2f}x from draw {late_from}, for wallets "
        f"with {late_played} or fewer draws played |",
    ])


def winner_table():
    out = ["| Field | T1 | T2 | T3 | Winners |", "|---:|---:|---:|---:|---:|"]
    for n in [100, 101, 150, 1_000, 10_000, 55_555, 111_111]:
        c = B.winner_counts(S, n)
        out.append(f"| {n:,} | {c[0]:,} | {c[1]:,} | {c[2]:,} | {sum(c):,} ({sum(c) * 100 / n:.2f}%) |")
    return "\n".join(out)


def draw_table(n, rows_to_show=None):
    g, rows, _, _ = season(flat(n))
    show = rows_to_show or [1, 2, 3, 4, 5, 10, 15, 20, 25, 26, 27, 28, 29, 30]
    out = ["| Draw | Pot | Sized | Share of pot | Rule | T1 each | T2 each | T3 each | T3 as tickets "
           "| Prize money per ticket |",
           "|---:|---:|---:|---:|---|---:|---:|---:|---:|---:|"]
    for r in rows:
        if r["draw"] not in show:
            continue
        h = r["heads"]
        out.append(f"| {r['draw']} | {usd(r['pot_before'], False)} | {usd(r['amount'], False)} | "
                   f"{r['amount'] * 100 / r['pot_before']:.2f}% | {BIND[r['bind']]} | {usd(h[0])} | "
                   f"{usd(h[1])} | {usd(h[2])} | {mult(h[2])} | {usd(r['owed'] // r['n'])} |")
    return g, rows, "\n".join(out)


def season_summary(n):
    g, rows, _, _ = season(flat(n))
    sold = n * T * S.draws
    paid = sum(r["owed"] for r in rows)
    lowest_t3 = min(r["heads"][2] for r in rows)
    lowest_draw = min(rows, key=lambda r: r["heads"][2])["draw"]
    return dict(n=n, sold=sold, per_draw=n * T, paid=paid, treasury=g.treasury,
                dust=g.beneficiary_owed, lowest_t3=lowest_t3, lowest_draw=lowest_draw,
                first=rows[0]["amount"], last=rows[-1]["amount"], last_t1=rows[-1]["heads"][0],
                rows=rows)


def summary_table(ns):
    out = ["| Wallets each draw | Ticket money a draw | A season | To players | To treasury | "
           "Left as rounding | Smallest T3 prize |",
           "|---:|---:|---:|---:|---:|---:|---:|"]
    for n in ns:
        s = season_summary(n)
        out.append(f"| {n:,} | {usd(s['per_draw'], False)} | {usd(s['sold'], False)} | "
                   f"{usd(s['paid'], False)} ({s['paid'] * 100 / s['sold']:.2f}%) | "
                   f"{usd(s['treasury'], False)} | {usd(s['dust'])} | "
                   f"{usd(s['lowest_t3'])} (draw {s['lowest_draw']}) |")
    return "\n".join(out)


def starts(n, s=S):
    """Net of an average-skill wallet that starts at draw q and buys every draw after, by q."""
    _, rows, _, _ = season(flat(n), s=s)
    value = [r["owed"] / r["n"] for r in rows]
    res = {}
    for q in range(1, s.draws + 1):
        played = cost = 0
        back = 0.0
        for d in range(q, s.draws + 1):
            late = d * 100 >= s.draws * s.late_from_pct and played * B.BPS < s.draws * s.late_below_bps
            cost += s.ticket * s.late_mult_bps // B.BPS if late else s.ticket
            back += value[d - 1]
            played += 1
        res[q] = (cost, back, (back - cost) / cost)
    return res


def start_table(n):
    res = starts(n)
    out = ["| Starts at draw | Tickets | Pays | Expected back | Net |", "|---:|---:|---:|---:|---:|"]
    for q in (1, 5, 8, 9, 10, 11, 12, 15, 20, 21, 22, 25, 28, 29, 30):
        cost, back, net = res[q]
        out.append(f"| {q} | {S.draws - q + 1} | {usd(cost)} | {usd(int(back))} | {net * 100:+.1f}% |")
    best_q = max(res, key=lambda q: res[q][2])
    return "\n".join(out), best_q, res[best_q][2], res[1][2]


NO_LATE = B.Settings(**{**S.__dict__, "late_mult_bps": B.BPS})
# The Base Sepolia demo (script/BullsSettings.sol): a lower minimum field. More tickets per
# wallet changes who holds the tickets, not the money, so the model needs only the field.
DEMO = B.Settings(**{**S.__dict__, "min_field": SHIP["demo_min"]})
DEMO_PER_WALLET = SHIP["demo_per_wallet"]


def raid_table(n):
    out = ["| Draw | Raid of 1% of the field | 10% | 50% | 100% | 200% |", "|---:|---:|---:|---:|---:|---:|"]
    best = None
    best_at_ticket = None
    for d in range(21, S.draws + 1):
        cells = []
        for frac in (1, 10, 50, 100, 200):
            w = n * frac // 100
            _, _, cost, back = season(flat(n), raid=dict(draw=d, wallets=w))
            net = (back - cost) / cost
            best = net if best is None or net > best else best
            cells.append(f"{net * 100:+.1f}%")
            # The same raid with no late price, run as its own season, for comparison.
            _, _, cost0, back0 = season(flat(n), raid=dict(draw=d, wallets=w), s=NO_LATE)
            at_ticket = (back0 - cost0) / cost0
            best_at_ticket = at_ticket if best_at_ticket is None or at_ticket > best_at_ticket else best_at_ticket
        out.append(f"| {d} | " + " | ".join(cells) + " |")
    return "\n".join(out), best, best_at_ticket


FALLING = [
    ("Flat 10,000", [10_000] * 30),
    ("Falls 15% from draw 21", [10_000] * 20 + [8_500] * 10),
    ("Falls 20% from draw 21", [10_000] * 20 + [8_000] * 10),
    ("Falls 30% from draw 21", [10_000] * 20 + [7_000] * 10),
    ("Falls 50% from draw 21", [10_000] * 20 + [5_000] * 10),
    ("Loses 2% a draw from draw 16", [10_000] * 15 + [round(10_000 * 0.98 ** k) for k in range(1, 16)]),
]


def falling_table():
    """A 1% raid by fresh wallets on draw 30, at the late price, against crowds that shrink."""
    out = ["| Crowd | Draw 30 prize money per ticket | 1% raid on draw 30 nets |", "|---|---:|---:|"]
    nets = {}
    for name, f in FALLING:
        _, rows, _, _ = season(f)
        per = rows[-1]["owed"] // rows[-1]["n"]
        w = f[-1] // 100
        _, _, cost, back = season(f, raid=dict(draw=30, wallets=w))
        net = (back - cost) / cost
        nets[name] = net
        out.append(f"| {name} | {usd(per)} | {net * 100:+.1f}% |")
    return "\n".join(out), nets


def shapes_table():
    shapes = {
        "Grows evenly, 1,000 to 10,000": [1_000 + (9_000 * (d - 1)) // 29 for d in range(1, 31)],
        "Triples at draw 20, 3,000 to 9,000": [3_000] * 19 + [9_000] * 11,
        "Triples at draw 28, 3,000 to 9,000": [3_000] * 27 + [9_000] * 3,
        "Halves at draw 15, 10,000 to 5,000": [10_000] * 14 + [5_000] * 16,
        "Falls 90% at draw 10, 10,000 to 1,000": [10_000] * 9 + [1_000] * 21,
        "Starts at 100, grows to 10,000": [round(100 * (100 ** ((d - 1) / 29))) for d in range(1, 31)],
        "Flat at the minimum, 100": [100] * 30,
    }
    out = ["| Crowd | Season ticket money | To players | Draws where a T3 prize is under the ticket |",
           "|---|---:|---:|---|"]
    for name, f in shapes.items():
        g, rows, _, _ = season(f)
        sold = sum(r["paid_in"] for r in rows)
        paid = sum(r["owed"] for r in rows)
        under = [f"{r['draw']} ({usd(r['heads'][2])})" for r in rows if r["heads"][2] < T]
        out.append(f"| {name} | {usd(sold, False)} | {paid * 100 / sold:.2f}% | "
                   f"{', '.join(under) if under else 'none'} |")
    return "\n".join(out)


def small_fields(lo=100, hi=3_000):
    """Draw one at every field size from lo to hi: where rounding the winner counts up leaves a
    tier-three prize under the ticket price."""
    rows = []
    for n in range(lo, hi + 1):
        g = B.Game(s=S)
        for w in range(n):
            g.buy(w)
        r = g.settle()
        rows.append((r["heads"][2], n, r["counts"]))
    under = sorted((x for x in rows if x[0] < T), key=lambda x: x[0])
    out = ["| Field | Winners T1 / T2 / T3 | Share winning | Draw one T3 prize |", "|---:|---|---:|---:|"]
    for h, n, c in under[:8]:
        out.append(f"| {n} | {c[0]} / {c[1]} / {c[2]} | {sum(c) * 100 / n:.2f}% | {usd(h)} |")
    return under, "\n".join(out)


def small_fields_at(opening_bps, lo=100, hi=3_000):
    """How many field sizes put draw one's tier-three prize under the ticket at this opening."""
    s = B.Settings(**{**S.__dict__, "opening_bps": opening_bps})
    under = 0
    for n in range(lo, hi + 1):
        g = B.Game(s=s)
        for w in range(n):
            g.buy(w)
        if g.settle()["heads"][2] < T:
            under += 1
    return under


def opening_threshold():
    lo, hi = 0, 10_000
    while hi - lo > 1:
        mid = (lo + hi) // 2
        s = B.Settings(**{**S.__dict__, "opening_bps": mid})
        g = B.Game(s=s)
        for w in range(10_000):
            g.buy(w)
        r = g.settle()
        if r["heads"][2] >= T:
            hi = mid
        else:
            lo = mid
    return hi


# ── Documents ────────────────────────────────────────────────────────────────


def economics_md():
    s10 = season_summary(10_000)
    _, _, t1000 = draw_table(1_000)
    _, _, t10000 = draw_table(10_000)
    _, _, t111 = draw_table(111_111)
    start_rows, best_q, best_start, full_season = start_table(10_000)
    fall_rows, fall_nets = falling_table()
    # Where the late price gives way: the deepest fall from draw 21 a raid still loses on, and the
    # shallowest it gains on.
    falls = sorted((int(k.split()[1].rstrip('%')), v) for k, v in fall_nets.items()
                   if k.startswith("Falls ") and k.endswith("from draw 21"))
    holds_at = max(pct for pct, net in falls if net < 0)
    gives_at = min(pct for pct, net in falls if net >= 0)
    assert holds_at < gives_at, "the late price holds at a deeper fall than one it gives way at"
    first_late = (S.draws * S.late_from_pct + 99) // 100
    late_most_played = (S.draws * S.late_below_bps - 1) // B.BPS
    raids, best_raid, best_raid_at_ticket = raid_table(10_000)
    thr = opening_threshold()
    under, small = small_fields()
    d_under = []
    d_worst = None
    small_top = max(n for _, n, _ in under)
    for n in range(DEMO.min_field, small_top + 1):
        g = B.Game(s=DEMO)
        for w in range(n):
            g.buy(w)
        r = g.settle()
        if r["heads"][2] < T:
            d_under.append(n)
        if d_worst is None or r["heads"][2] < d_worst[0]:
            d_worst = (r["heads"][2], n, r["counts"])
    d_flat = max(sum(1 for r in season(flat(n), s=DEMO)[1] if r["heads"][2] < T) for n in d_under)
    alt_open = 3_760
    alt_under = small_fields_at(alt_open)
    w_h, w_n, w_c = under[0]
    flat_under = max(sum(1 for r in season(flat(n))[1] if r["heads"][2] < T) for _, n, _ in under)
    flat_under_text = "draw one is the only draw" if flat_under == 1 else f"at most {flat_under} draws are"
    return f"""# Economics

Every figure on this page is generated by `sim/economics.py` from `sim/bulls.py`, a model of the
contract's money that `test/Season.t.sol` holds to the compiled contract to the unit across four
seasons, cancelled draws, a late crowd and a stall included. `python3 sim/economics.py
--check` fails if this page differs from what the generator writes.

**Read every figure as a result under assumptions, not a promise.** The main one: every ticket is
of average skill, so a ticket's expected prize is its draw's prize money divided by the field.
That is the right yardstick for what the game pays the crowd as a whole, and for pricing a raid
by wallets that predict no better than anyone else. A good predictor does better than these
figures and a poor one worse, and nothing here prices skill. Where a T3 prize clears the ticket
price below, that is the settings tuned to aim at it for the crowds shown, not a property the
contract guarantees.

## The settings these figures use

{settings_table()}

## Winners per draw

Winner counts are exact: tier one is the closest {S.t1_win_bps / 100:.0f}% of tickets rounded up, tiers
one and two together the closest {(S.t1_win_bps + S.t2_win_bps) / 100:.0f}% rounded up, all three the closest
{(S.t1_win_bps + S.t2_win_bps + S.t3_win_bps) / 100:.0f}% rounded up. Ties do not stretch a tier: between
tickets at the same prediction the one bought first ranks first, and between two predictions the
same distance either side of the price the one below ranks first.

{winner_table()}

## A season of 10,000 wallets

10,000 wallets, one {usd(T, False)} ticket each, every draw: {usd(10_000 * T, False)} of ticket money a draw,
{usd(s10['sold'], False)} a season. {usd(s10['paid'], False)} goes to players
({s10['paid'] * 100 / s10['sold']:.2f}%), {usd(s10['treasury'], False)} to the treasury, and
{usd(s10['dust'])} is left as rounding for the beneficiary.

"Pot" is the prize pot when the draw is sized, this draw's tickets included. "Sized" is what
SeasonArc gives the draw, and "share of pot" is that as a share of the pot: {S.opening_bps / 100:.0f}% on draw one by
setting, then whatever the arc solves, and the whole pot on the last draw. "Rule" is which of
SeasonArc's rules decided it. Tier prizes
are per winner. "Prize money per ticket" is the draw's prize money over the field, which is what
an average-skill ticket is worth.

{t10000}

The prize rises draw on draw, and the last draw is the largest: it is sized to the whole pot and
withholds no reseed, so the {S.reseed_bps / 100:.0f}% every other draw returns is paid out across the three
tiers in their usual proportions.

## Smaller and larger crowds

1,000 wallets each draw:

{t1000}

111,111 wallets each draw, the field cap:

{t111}

The shape does not depend on the crowd's size: with the same number of wallets every draw, the
prizes scale with the field.

{summary_table([100, 1_000, 10_000, 111_111])}

## Why draw one is sized to {S.opening_bps / 100:.0f}%

Draw one has no earlier draw to grow from, so SeasonArc sizes it to a fixed share of the pot.
With a flat field of 10,000 at these settings, the lowest opening share at which draw one's T3
prize reaches the {usd(T, False)} ticket is {thr / 100:.2f}%. The shipped {S.opening_bps / 100:.0f}% clears it by {(S.opening_bps - thr) / 100:.2f}
percentage points: draw one's T3 prize is {usd(s10['rows'][0]['heads'][2])}.

## Small fields and rounding

Winner counts round up, so in a field that does not divide evenly the tiers take a little more
than {S.t1_win_bps / 100:.0f}%, {S.t2_win_bps / 100:.0f}% and {S.t3_win_bps / 100:.0f}%. In a large field that is a fraction of a winner. In a small one it is not:
at {w_n} tickets the closest {sum(w_c)} win ({w_c[0]}, {w_c[1]} and {w_c[2]}), which is {sum(w_c) * 100 / w_n:.2f}% of the
field, and draw one's tier-three pool is shared {w_c[2]} ways where {S.t3_win_bps / 100:.0f}% of the field is {w_n * S.t3_win_bps / B.BPS:.2f}.

Of the field sizes from 100 to 3,000, {len(under)} put draw one's tier-three prize under the {usd(T, False)}
ticket, all of them at {max(x[1] for x in under)} tickets or fewer. The lowest:

{small}

Later draws grow away from it: in a flat season at any of these sizes, {flat_under_text} under
the ticket. A larger opening share, a higher minimum field or rounding the tier-three count
down would each move it. At an opening of {alt_open / 100:.1f}%, {'none' if alt_under == 0 else alt_under} of these field sizes would be
under the ticket, but the first draws would take more of the pot and the last ones less; the shipped
settings keep {S.opening_bps / 100:.0f}% and accept the small-field shortfall.

## Demo settings

The demo on Base Sepolia keeps every money rule and changes three settings: a draw runs with
{DEMO.min_field} tickets rather than {S.min_field}, a wallet may hold {DEMO_PER_WALLET} tickets in a draw, and there is no
sequencer check. The lower minimum lets a small group of testers keep draws running. Its cost is
the rounding above, reaching further down: from {DEMO.min_field} to {small_top} tickets, {len(d_under)} field sizes put draw
one's tier-three prize under the {usd(T, False)} ticket, the lowest {usd(d_worst[0])} at {d_worst[1]} tickets
({d_worst[2][0]} / {d_worst[2][1]} / {d_worst[2][2]} winners), and in a flat season at any of these sizes at most {d_flat} draws are
under the ticket.

## Different crowds

What happens when the crowd is not flat. A falling crowd is the hard case: SeasonArc sizes each
draw from the last draw's prize scaled to the new field, so a fall shrinks the prize with the
field, but the pot was built by the larger crowd.

{shapes_table()}

## The late-entry price

The rising arc makes a late ticket worth more than an early one, so a wallet could skip the
cheap early draws and buy only the rich ones. The late-entry price is there to make that cost
more: from draw {first_late}, a wallet that has played {late_most_played} or fewer draws pays {S.late_mult_bps / B.BPS:.2f}x.

An average-skill wallet that starts at a given draw and buys every draw after it:

{start_rows}

A whole season nets {full_season * 100:+.1f}%, the treasury's share: across a season, average-skill
tickets get back what the crowd as a whole gets back. The best start over every draw is draw {best_q}, at
{best_start * 100:+.1f}%. That wallet skips the early draws, whose tickets are worth least, and has still
played enough draws by draw {first_late} to pay the ticket price. Starting later than that costs more,
because the late price applies.

One-draw raids: fresh wallets, each buying one ticket at the late price into a single late draw,
sized against a field of 10,000. Net is the raid's average-skill share of that draw's prizes
against what it paid.

{raids}

Against this steady crowd {'every cell is a loss' if best_raid < 0 else 'not every cell is a loss'}; the best is {best_raid * 100:+.1f}%. At the ticket price
instead of the late price, the best of the same raids would net {best_raid_at_ticket * 100:+.1f}%, which is what the
late price is there to remove.

## When the crowd shrinks

The late price is a fixed multiple of the ticket. What a late ticket is worth is the draw's prize
money over its field, and the pot those prizes come from was built by the crowd that played
earlier. When the crowd shrinks late in the season, that pot is shared by fewer tickets, so every
late ticket is worth more: the loyal wallets' tickets at the ticket price, and a fresh wallet's at
the late price. Past a point the fresh wallet comes out ahead at average skill. What a raid wins
comes out of the same draw's prizes, so it is taken from the wallets that stayed; the contract's
books are unaffected.

{fall_rows}

In these runs the late price holds while the crowd falls {holds_at}% from draw {first_late} and gives way at {gives_at}%.
KNOWN_ISSUES 11 lists alternatives.

## What is not modelled

- Skill. Every ticket is average.
- Gas. A buy and a claim cost gas on top of the ticket; GAS.md has the figures.
- A crowd that reacts to prizes. Each crowd above is fixed in advance.
- Cancelled draws, beyond the season test's traces: a draw under the minimum field refunds and
  reruns, which delays a season without changing its money, unless cancellations reach the
  {SHIP['halt_d']}-day sales stop and the season ends in a stall close (KNOWN_ISSUES 16).
"""


README_BLOCK = "<!-- figures:season-10000 -->"
README_END = "<!-- /figures -->"


def readme_block():
    s = season_summary(10_000)
    r = s["rows"]
    k = B.winner_counts(S, 10_000)
    return "\n".join([
        README_BLOCK,
        "| | Draw 1 | Draw 10 | Draw 20 | Draw 29 | Draw 30 |",
        "|---|---:|---:|---:|---:|---:|",
        "| Sized | " + " | ".join(usd(r[d - 1]["amount"], False) for d in (1, 10, 20, 29, 30)) + " |",
        f"| T1 each ({k[0]} winners) | " + " | ".join(usd(r[d - 1]["heads"][0]) for d in (1, 10, 20, 29, 30)) + " |",
        f"| T2 each ({k[1]} winners) | " + " | ".join(usd(r[d - 1]["heads"][1]) for d in (1, 10, 20, 29, 30)) + " |",
        f"| T3 each ({k[2]} winners) | " + " | ".join(usd(r[d - 1]["heads"][2]) for d in (1, 10, 20, 29, 30)) + " |",
        "",
        textwrap.fill(f"10,000 wallets, one {usd(T, False)} ticket each, every draw: {usd(s['sold'], False)} a season, "
                      f"of which {usd(s['paid'], False)} ({s['paid'] * 100 / s['sold']:.2f}%) goes to "
                      f"players and {usd(s['treasury'], False)} to the treasury.", 100),
        README_END,
    ])


def splice(text, block):
    a = text.index(README_BLOCK)
    b = text.index(README_END) + len(README_END)
    return text[:a] + block + text[b:]


def reflow(text):
    """Re-wraps plain paragraphs at 100 columns; tables, headings and lists are left as they are."""
    out = []
    for block in text.split("\n\n"):
        lines = block.split("\n")
        plain = all(l and not l.startswith(("|", "#", "-", " ", "<!--", "`")) for l in lines)
        if plain:
            out.append(textwrap.fill(" ".join(l.strip() for l in lines), 100,
                                     break_on_hyphens=False, break_long_words=False))
        else:
            out.append(block)
    return "\n\n".join(out)


def main():
    check = "--check" in sys.argv
    econ_path = os.path.join(ROOT, "ECONOMICS.md")
    readme_path = os.path.join(ROOT, "README.md")
    econ = reflow(economics_md())
    readme = open(readme_path).read()
    readme_new = splice(readme, readme_block())
    if check:
        bad = []
        if open(econ_path).read() != econ:
            bad.append("ECONOMICS.md")
        if readme != readme_new:
            bad.append("README.md")
        if bad:
            print("figures differ from the model: " + ", ".join(bad))
            sys.exit(1)
        print("figures match the model")
        return
    open(econ_path, "w").write(econ)
    open(readme_path, "w").write(readme_new)
    print("wrote ECONOMICS.md and the README figure block")


if __name__ == "__main__":
    main()
