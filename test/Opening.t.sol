// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {SeasonArc} from "season-arc/SeasonArc.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {SeasonArcCopy} from "../script/SeasonArcCopy.sol";

/// @notice BULLSTF'S OPENING SHARE, pinned. Draw one is sized to 50% of the pot. These tests
///         run whole seasons through the linked SeasonArc library the way `BullsTF.settleDraw`
///         calls it, at the shipped settings: the last prize handed to the library is scaled
///         to this draw's field (and floored at 1), the reseed stays in the pot, the closing
///         draw pays the reseed out, and each tier's pool is divided among a winner count that
///         rounds up. `test/Season.t.sol` holds the contract to the same arithmetic, to the unit,
///         through four seasons.
///
///         The shipped settings have no late-entry price; one test adds one to show its effect.
///         Free tickets bring no money and are not counted for sizing or winner numbers, so
///         they change nothing measured here.
///
///         Two measures. The DRAW'S PRIZE is what a draw is sized to. The PRIZE PER TICKET is
///         that divided by the tickets in the draw: when players leave, the draw's prize can
///         fall while each remaining ticket's share of it rises.
contract OpeningTest is Test {
    /// @dev The library is linked to the shipping copy's address; these tests call it directly,
    ///      so the copy is placed first.
    function setUp() public {
        SeasonArcCopy.place();
    }

    uint256 internal constant BPS = 10_000;

    struct Draw {
        uint256 n;
        uint256 amount;
        uint256[3] counts;
        uint256[3] heads;
    }

    function _s() internal pure returns (BullsSettings.Params memory) {
        return BullsSettings.shared();
    }

    // One draw's tiers, as the contract splits them.
    function _split(uint256 amount, uint256 n, bool closing)
        internal
        pure
        returns (uint256[3] memory counts, uint256[3] memory heads, uint256 owed)
    {
        BullsSettings.Params memory s = _s();
        uint256 base = closing ? BPS - s.e.reseedBps : BPS;
        uint256 reseed = closing ? 0 : (amount * s.e.reseedBps) / BPS;
        uint256[3] memory pools;
        pools[0] = (amount * s.e.t1PrizeBps) / base;
        pools[1] = (amount * s.e.t2PrizeBps) / base;
        pools[2] = amount - reseed - pools[0] - pools[1];
        uint256 k1 = (n * s.e.t1WinBps + BPS - 1) / BPS;
        uint256 k2 = (n * (s.e.t1WinBps + s.e.t2WinBps) + BPS - 1) / BPS;
        uint256 k3 = (n * (s.e.t1WinBps + s.e.t2WinBps + s.e.t3WinBps) + BPS - 1) / BPS;
        counts = [k1, k2 - k1, k3 - k2];
        for (uint256 i; i < 3; i++) {
            heads[i] = pools[i] / counts[i];
            owed += heads[i] * counts[i];
        }
    }

    // A season of `fields.length` draws, one field per draw, at `openingBps`.
    function _season(uint256[] memory fields, uint256 openingBps) internal returns (Draw[] memory d) {
        return _run(fields, openingBps, false);
    }

    // The same, with a late-entry price (from draw 21 of 30, 2.25x for a wallet with 10 or fewer
    // draws played; the shipped settings have none) charged as the game charges it, for a crowd
    // that only grows: wallet w first plays the first draw whose field is above w, so from draw 21
    // the wallets that joined in the last ten draws (those above draw d-11's field) pay the late
    // price. The premium reaches the pot; the income handed to SeasonArc is at the ticket price.
    function _seasonWithLatePrice(uint256[] memory fields, uint256 openingBps) internal returns (Draw[] memory d) {
        return _run(fields, openingBps, true);
    }

    function _run(uint256[] memory fields, uint256 openingBps, bool late) internal returns (Draw[] memory d) {
        BullsSettings.Params memory s = _s();
        if (late) {
            s.e.lateFromPct = 69;
            s.e.lateMultBps = 22_500;
        }
        uint256 draws = fields.length;
        d = new Draw[](draws);
        uint256 pot;
        uint256 lastPaid;
        uint256 lastField;
        for (uint256 i; i < draws; i++) {
            uint256 n = fields[i];
            uint256 income = (n * s.ticketPrice * (BPS - s.e.treasuryBps)) / BPS;
            pot += income;
            uint256 drawNo = i + 1;
            if (late && drawNo * 100 >= draws * s.e.lateFromPct && drawNo > 11) {
                uint256 lateTickets = n - fields[drawNo - 12];
                uint256 premium = (s.ticketPrice * (s.e.lateMultBps - BPS)) / BPS;
                pot += (lateTickets * premium * (BPS - s.e.treasuryBps)) / BPS;
            }
            uint256 anchor = lastPaid;
            if (anchor > 0 && lastField > 0) {
                anchor = (anchor * n) / lastField;
                if (anchor == 0) anchor = 1;
            }
            (uint256 amount,) = SeasonArc.size(pot, anchor, draws - i, income, s.e.reseedBps, openingBps);
            assertLe(amount, pot, "a draw was sized above the pot");
            assertGt(amount, 0, "a draw was sized to nothing");
            (uint256[3] memory counts, uint256[3] memory heads, uint256 owed) = _split(amount, n, i + 1 == draws);
            pot -= owed;
            d[i] = Draw(n, amount, counts, heads);
            lastPaid = amount;
            lastField = n;
        }
    }

    function _falls(Draw[] memory d) internal pure returns (uint256 f) {
        for (uint256 i = 1; i < d.length; i++) if (d[i].amount < d[i - 1].amount) f++;
    }

    function _ticketFalls(Draw[] memory d) internal pure returns (uint256 f) {
        for (uint256 i = 1; i < d.length; i++) if (d[i].amount * d[i - 1].n < d[i - 1].amount * d[i].n) f++;
    }

    // A field of `n0` losing `tenthsOfPct`/10 % a draw, compounding, never below 100.
    function _shrinking(uint256 n0, uint256 tenthsOfPct) internal pure returns (uint256[] memory f) {
        f = new uint256[](30);
        uint256 c = n0 * 1e6;
        for (uint256 i; i < 30; i++) {
            f[i] = c / 1e6 < 100 ? 100 : c / 1e6;
            c = (c * (1_000 - tenthsOfPct)) / 1_000;
        }
    }

    // ---------------------------------------------------------------- the shipped opening

    /// @dev At the shipped 50%, draw one's tier-three prize at 10,000 wallets is $14.67, above
    ///      the $10 ticket. Tier three is 22% of the prize shared by 6% of the field, so each
    ///      tier-three prize on draw one is about $29.33 times the opening share: 35% is the
    ///      lowest whole percent that keeps it above the ticket, and at 34% it falls under.
    function test_theShippedOpeningKeepsDrawOneAboveTheTicket() public {
        BullsSettings.Params memory s = _s();
        assertEq(s.openingBps, 5_000, "the shipped opening");
        uint256[] memory f = new uint256[](30);
        for (uint256 i; i < 30; i++) f[i] = 10_000;
        Draw[] memory at = _season(f, 5_000);
        Draw[] memory lowest = _season(f, 3_500);
        Draw[] memory below = _season(f, 3_400);
        assertEq(at[0].heads[2], 14_666_666, "draw one's tier-three prize at 50%");
        assertEq(lowest[0].heads[2], 10_266_666, "at 35%");
        assertGt(lowest[0].heads[2], s.ticketPrice, "at 35% it is above the ticket");
        assertLt(below[0].heads[2], s.ticketPrice, "at 34% it is under the ticket");
    }

    /// @dev A steady crowd of 10,000 climbs on every draw, from $40,000 to $163,764.32, about
    ///      4.1 times.
    function test_aSteadyCrowdClimbsAboutFourFold() public {
        uint256[] memory f = new uint256[](30);
        for (uint256 i; i < 30; i++) f[i] = 10_000;
        Draw[] memory d = _season(f, _s().openingBps);
        assertEq(_falls(d), 0, "a steady crowd had a draw sized below the one before");
        assertEq(d[0].amount, 40_000e6, "draw one");
        assertEq(d[29].amount, 163_764_322_600, "the closing draw");
        assertEq((d[29].amount * 100) / d[0].amount, 409, "closing over draw one, x100");
    }

    // ---------------------------------------------------------------- a shrinking crowd

    /// @dev At the shipped 50%, a field of 10,000 losing 3% a draw has no draw sized below the
    ///      one before; losing 5% a draw (2,259 left at the close) it has 8, and losing 8% (890
    ///      left) 17. At 35% the 5% shrink has none and the 8% shrink 12. In every one of these
    ///      the prize per ticket does not fall.
    function test_theShippedOpeningAndAShrinkingCrowd() public {
        assertEq(_falls(_season(_shrinking(10_000, 30), 5_000)), 0, "a fall at a 3% shrink");
        assertEq(_falls(_season(_shrinking(10_000, 50), 5_000)), 8, "falls at a 5% shrink");
        assertEq(_falls(_season(_shrinking(10_000, 80), 5_000)), 17, "falls at an 8% shrink");
        assertEq(_falls(_season(_shrinking(10_000, 50), 3_500)), 0, "a fall at 35% and a 5% shrink");
        assertEq(_falls(_season(_shrinking(10_000, 80), 3_500)), 12, "falls at 35% and an 8% shrink");
        assertEq(_ticketFalls(_season(_shrinking(10_000, 80), 5_000)), 0, "the prize per ticket fell");
    }

    /// @dev The highest opening, to the nearest 1%, at which a field of 10,000 shrinking at a
    ///      steady rate has no draw sized below the one before, pinned from both sides. At a 2%
    ///      shrink every opening the contract accepts (10% to 50%) carries it.
    function test_theHighestOpeningAShrinkingCrowdAllows() public {
        assertEq(_falls(_season(_shrinking(10_000, 20), 5_000)), 0, "a fall at 50% and a 2% shrink");
        uint256[3] memory rate = [uint256(50), 80, 100];   // tenths of a percent a draw
        uint256[3] memory most = [uint256(4_700), 2_500, 1_600];
        for (uint256 i; i < 3; i++) {
            uint256[] memory f = _shrinking(10_000, rate[i]);
            assertEq(_falls(_season(f, most[i])), 0, "a fall at the opening the shrink allows");
            assertGt(_falls(_season(f, most[i] + 100)), 0, "no fall 1% above it");
        }
    }

    // ---------------------------------------------------------------- the prize per ticket

    /// @dev Players leave and none join, a little at a time or most of them at once. At every
    ///      opening the contract accepts, no draw's prize per ticket is below the one before:
    ///      the draw's prize may fall, but it is shared by fewer.
    function testFuzz_playersLeavingDoNotLowerThePrizePerTicket(uint256 rand, uint256 n0, uint256 openingBps)
        public
    {
        n0 = bound(n0, 100, 111_111);
        openingBps = bound(openingBps, 1_000, 5_000);
        uint256[] memory f = new uint256[](30);
        uint256 c = n0;
        for (uint256 i; i < 30; i++) {
            f[i] = c;
            uint256 r = uint256(keccak256(abi.encode(rand, i)));
            if (r % 100 < 5) c = (c * (10 + ((r >> 8) % 90))) / 100;          // most of the field leaves
            else if (r % 100 < 60) c = (c * (920 + ((r >> 8) % 81))) / 1_000; // up to 8% leaves
            if (c < 100) c = 100;
        }
        assertEq(_ticketFalls(_season(f, openingBps)), 0, "players left and the prize per ticket fell");
    }

    /// @dev A crowd that grows 1%, 2%, 3% or 5% a draw, at openings of 10%, 35% and 50%. With a
    ///      late-entry price charged, no draw's prize per ticket is below the one before. Without
    ///      one, as shipped, a crowd growing 5% a draw has one such draw, the closing one, by
    ///      about 1% at 35% and 1.3% at 50%: SeasonArc forecasts this draw's income for the rest
    ///      of the season, so a crowd that keeps growing outruns the forecast a little.
    function test_aGrowingCrowdDoesNotLowerThePrizePerTicket() public {
        uint256[4] memory rate = [uint256(10), 20, 30, 50];
        uint256[3] memory open = [uint256(1_000), 3_500, 5_000];
        for (uint256 i; i < 4; i++) {
            uint256[] memory f = new uint256[](30);
            uint256 c = 1_000 * 1e6;
            for (uint256 j; j < 30; j++) {
                f[j] = c / 1e6;
                c = (c * (1_000 + rate[i])) / 1_000;
            }
            for (uint256 k; k < 3; k++) {
                assertEq(_ticketFalls(_seasonWithLatePrice(f, open[k])), 0, "a growing crowd lowered the prize per ticket");
            }
            for (uint256 k; k < 3; k++) {
                Draw[] memory flat = _season(f, open[k]);
                if (rate[i] < 50 || k == 0) {
                    assertEq(_ticketFalls(flat), 0, "without the late price: a fall");
                    continue;
                }
                assertEq(_ticketFalls(flat), 1, "without the late price: one fall");
                assertLt(flat[29].amount * flat[28].n, flat[28].amount * flat[29].n, "at the closing draw");
                assertGe(flat[29].amount * flat[28].n * 100, flat[28].amount * flat[29].n * 98, "of under 2%");
            }
        }
    }

    /// @dev The prize per ticket is not quite the prize per winner: winner counts round up. In a
    ///      small field that shrinks without a tier losing a winner, that tier's pool is shared
    ///      as many ways as before, so each prize in it falls even though the prize per ticket
    ///      rose. From 150 tickets to 101, tier one keeps two winners and each tier-one prize
    ///      falls by more than a quarter.
    function test_aSmallFieldThatShrinksCanLowerATierPrize() public {
        uint256[] memory f = new uint256[](30);
        for (uint256 i; i < 30; i++) f[i] = i == 0 ? 150 : 101;
        Draw[] memory d = _season(f, _s().openingBps);
        assertEq(d[0].counts[0], 2, "two tier-one winners at 150");
        assertEq(d[1].counts[0], 2, "still two at 101");
        assertEq(_ticketFalls(d), 0, "the prize per ticket does not fall");
        assertLt(d[1].heads[0] * 100, d[0].heads[0] * 75, "each tier-one prize falls by more than 25%");
    }

    /// @dev Winner counts round up, so a field that GROWS past a whole hundred gains a tier-one
    ///      winner, and each tier-one prize in it is shared more ways. From 100 tickets to 101,
    ///      tier one goes from one winner to two: the prize per ticket rises, each tier-one
    ///      prize roughly halves. ECONOMICS.md, "Small fields and rounding", has the effect by
    ///      field size.
    function test_aFieldThatGrowsPastAHundredAddsATierOneWinner() public {
        uint256[] memory f = new uint256[](30);
        for (uint256 i; i < 30; i++) f[i] = i == 0 ? 100 : 101;
        Draw[] memory d = _season(f, _s().openingBps);
        assertEq(d[0].counts[0], 1, "one tier-one winner at 100");
        assertEq(d[1].counts[0], 2, "two at 101");
        assertEq(_ticketFalls(d), 0, "the prize per ticket does not fall");
        assertLt(d[1].heads[0] * 10, d[0].heads[0] * 6, "each tier-one prize falls by more than 40%");
    }
}
