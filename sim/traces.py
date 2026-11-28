# SPDX-License-Identifier: MIT
"""
Writes the season traces that test/Season.t.sol replays on the compiled contract.

Run from the repository root: python3 sim/traces.py

Each file opens with the number of epochs, then has one line per epoch:
    n status paid amount bind head1 head2 head3 potAfter treasury refundsOwed
status 1 is a resolved draw, 2 a cancelled one, 3 a stall close of an open draw (then amount is
the sweep rate, bind is unused and head1 is what went to the beneficiary).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bulls as B  # noqa: E402

TRACES = {
    "flat100": [100] * 30,
    "growth": [100 + (500 * e) // 29 for e in range(30)],
    # Two cancelled epochs (60 and 90 tickets), and a late crowd of fresh wallets at the end,
    # under a late-entry price (bulls.LATE_PRICE), which the shipped settings leave off.
    "bumpy": [150] * 7 + [60] + [140] * 12 + [90] + [160] * 8 + [700] * 3,
    # Twelve draws, then a thirteenth that is never settled and is closed by the stall hatch.
    "stall": [200] * 13,
}


def write(name, fields, out_dir):
    s = B.LATE_PRICE if name == "bumpy" else B.SHIPPED
    g = B.Game(s=s)
    lines = []
    stall = name == "stall"
    for e, n in enumerate(fields):
        paid = sum(g.buy(w) for w in range(n))
        if stall and e == len(fields) - 1:
            r = g.stall_close()
            lines.append([n, 3, paid, r["sweep_rate"], 0, r["to_beneficiary"], 0, 0, g.pot, g.treasury,
                          g.refunds_owed])
            break
        r = g.settle()
        if r["status"] == "cancelled":
            lines.append([n, 2, paid, 0, 0, 0, 0, 0, g.pot, g.treasury, g.refunds_owed])
        else:
            h = r["heads"]
            lines.append([n, 1, paid, r["amount"], r["bind"], h[0], h[1], h[2], g.pot, g.treasury,
                          g.refunds_owed])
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
