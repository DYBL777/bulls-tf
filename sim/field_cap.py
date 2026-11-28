# SPDX-License-Identifier: MIT
"""What a season looks like at different field caps, on the shipped settings (MODEL, not a
measurement). OPERATIONS.md, "Choosing a field cap", quotes the output.

    python3 sim/field_cap.py                  10,000, 111,111, 500,000 and 1,000,000
    python3 sim/field_cap.py 5000 250000      any crowd sizes
    python3 sim/field_cap.py --draws 52 ...   a season of another length

Every draw of the season is full at the size given, one $10 ticket per wallet. Free tickets bring
no money and are not counted for sizing or winner numbers, so they change no figure here. It runs run() from sim/bulls.py, the model test/Season.t.sol holds to the contract
to the unit; the game holds USDC and earns nothing on it, so there is no yield to model. The
keeper columns count reports: settling takes the calls GAS.md measures, and crediting takes one
report per 100 tickets (CREDIT_BATCH), one report a run.
"""
import dataclasses
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bulls as B  # noqa: E402

U = B.U
CREDIT_BATCH = 100
RUN_MINUTES = 3          # the shipped CRE schedule (cre/workflow/config.staging.json)


def season(n, draws):
    s = dataclasses.replace(B.SHIPPED, draws=draws)
    g, rows = B.run([n] * draws, s)
    assert g.ended and all(r["status"] == "resolved" for r in rows)
    sales = sum(r["paid"] for r in rows)
    prizes = sum(r["owed"] for r in rows)
    return dict(
        n=n, sales=sales, prizes=prizes, treasury=g.treasury, residue=g.beneficiary_owed,
        t1=(rows[0]["heads"][0], rows[-1]["heads"][0]),
        t3=(rows[0]["heads"][2], rows[-1]["heads"][2]),
        counts=rows[0]["counts"],
        peak=max(r["pot_before"] for r in rows),
        reports=math.ceil(n / CREDIT_BATCH),
    )


def money(x):
    x /= U
    return f"${x / 1e6:,.1f}M" if x >= 1e6 else f"${x / 1e3:,.0f}k" if x >= 1e3 else f"${x:,.2f}"


def main(argv):
    draws = 30
    if "--draws" in argv:
        i = argv.index("--draws")
        draws = int(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    sizes = [int(a.replace(",", "").replace("_", "")) for a in argv] or [10_000, 111_111, 500_000, 1_000_000]
    print(f"{draws} draws, every draw full, one $10 ticket per wallet (model)")
    print("    tickets    sales      back to players   treasury   top prize per winner   bottom prize per winner"
          "   winners per draw         peak pot   credit reports   crediting, a run")
    print("    a draw     a season                                  draw 1 to last         draw 1 to last"
          "            top / middle / bottom             per draw         every 3 minutes")
    for n in sizes:
        r = season(n, draws)
        back = r["prizes"]
        c = r["counts"]
        winners = f"{c[0]:,} / {c[1]:,} / {c[2]:,}"
        print(f"    {n:>9,}  {money(r['sales']):>9}  {money(back):>9} {back * 100 / r['sales']:5.1f}%"
              f"  {money(r['treasury']):>9}   {money(r['t1'][0]):>8} to {money(r['t1'][1]):<9}"
              f"  {money(r['t3'][0]):>7} to {money(r['t3'][1]):<9}   {winners:<24}"
              f"  {money(r['peak']):>8}   {r['reports']:>8,}       {r['reports'] * RUN_MINUTES / 60:6.1f} hours")


if __name__ == "__main__":
    main(sys.argv[1:])
