# SPDX-License-Identifier: MIT
"""
Writes the season traces that test/Season.t.sol replays on the compiled contract.

Run from the repository root: python3 sim/traces.py

Each file opens with the number of epochs, then has one line per epoch:
    n status paid amount bind head1 head2 head3 potAfter treasury refundsOwed sealed
status 1 is a resolved draw, 2 a cancelled one, 3 a stall close of an open draw (then amount is
the sweep rate, bind is unused and head1 is what went to the beneficiary). `sealed` is how many of
the epoch's tickets, the last bought, are left sealed through settlement; the heads are the prizes
per winner after any closing-draw share-out.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bulls as B  # noqa: E402

TRACES = {
    "flat100": [100] * 30,
    "growth": [100 + (500 * e) // 29 for e in range(30)],
    # Two cancelled epochs (60 and 90 tickets), and a late crowd of fresh wallets at the end.
    "bumpy": [150] * 7 + [60] + [140] * 12 + [90] + [160] * 8 + [700] * 3,
    # Twelve draws, then a thirteenth that is never settled and is closed by the stall hatch.
    "stall": [200] * 13,
    # Thirty draws of 150 (winner lines 1, 5 and 9). Draw 4 opens 3 tickets (tiers two and three
    # fill short), draw 9 opens none (cancelled, and the draw reruns), draw 15 opens 10, and the
    # closing draw opens 7, so its short tier three is shared by the winners found.
    "sealed": [(150, {3: 147, 8: 150, 15: 140, 30: 143}.get(e, 0)) for e in range(31)],
}


def write(name, fields, out_dir):
    s = B.SHIPPED
    g = B.Game(s=s)
    lines = []
    stall = name == "stall"
    for e, f in enumerate(fields):
        n, sealed = f if isinstance(f, tuple) else (f, 0)
        paid = sum(g.buy(w, opened=w < n - sealed) for w in range(n))
        if stall and e == len(fields) - 1:
            r = g.stall_close()
            lines.append([n, 3, paid, r["sweep_rate"], 0, r["to_beneficiary"], 0, 0, g.pot, g.treasury,
                          g.refunds_owed, sealed])
            break
        r = g.settle()
        if r["status"] == "cancelled":
            lines.append([n, 2, paid, 0, 0, 0, 0, 0, g.pot, g.treasury, g.refunds_owed, sealed])
        else:
            h = r["heads"]
            lines.append([n, 1, paid, r["amount"], r["bind"], h[0], h[1], h[2], g.pot, g.treasury,
                          g.refunds_owed, sealed])
    path = os.path.join(out_dir, f"trace_{name}.txt")
    with open(path, "w") as f:
        f.write(f"{len(lines)}\n")
        for ln in lines:
            f.write(" ".join(str(x) for x in ln) + "\n")
    return path, g


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    out = os.path.join(root, "test", "data")
    os.makedirs(out, exist_ok=True)
    for name, fields in TRACES.items():
        path, g = write(name, fields, out)
        print(f"{os.path.relpath(path, root)}: {len(fields)} epochs, ended={g.ended}")


if __name__ == "__main__":
    main()
