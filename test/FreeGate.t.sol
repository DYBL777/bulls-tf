// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "../script/BullsSettings.sol";
import {InvariantsLateRulesTest} from "./InvariantsLateRules.t.sol";

/// @notice Free tickets behind a played-draws gate: one free ticket a draw from FREE_FROM draws
///         played, one more each FREE_STEP draws after, up to FREE_MAX, only alongside a paid
///         ticket in that draw. Run here as a 24-draw season at one ticket price throughout,
///         gate 10, step 3, at most 2. The crowd buys 2 tickets a draw, so its usual buy (2) does
///         not hold the step back; UsualBuyTest covers that cap.
contract FreeGateTest is Base {
    uint256 internal constant DRAWS = 24;
    uint256 internal constant CROWD = 40;
    uint256 internal constant PX = 300_000;         // $3,000 in cents

    function _rules() internal pure returns (BullsTF.FreeRules memory l) {
        l.freeMax = 2;
        l.freeFrom = 10;
        l.freeStep = 3;
    }

    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.totalDraws = DRAWS;
        p.minField = 34;
        p.maxPerWallet = 20;
        p.e.lateMultBps = 10_000;                   // one ticket price all season
        p.l = _rules();
    }

    function setUp() public override {
        super.setUp();
        _start();
    }

    function _crowd() internal {
        for (uint256 i = 1; i <= CROWD; i++) { _buy(i, PX - CROWD / 2 + i); _buy(i, PX + CROWD / 2 + i); }
    }

    function _claim(uint256 i, uint256 n) internal {
        uint256[] memory preds = new uint256[](n);
        for (uint256 k; k < n; k++) preds[k] = PX + k;
        vm.prank(_wallet(i));
        g.claimFreeTickets(preds);
    }

    function _playTo(uint256 draw) internal {
        while (g.currentDraw() < draw) {
            _crowd();
            _settleAt(int256(PX) * 1e6);
            _assertBooks();
        }
    }

    function test_gate_opensAtTheGateRisesByStepAndStopsAtTheMax() public {
        for (uint256 d = 1; d <= DRAWS; d++) {
            assertEq(g.currentDraw(), d);
            _crowd();
            uint256 played = d - 1;
            uint256 want = played < 10 ? 0 : played < 13 ? 1 : 2;
            assertEq(g.freeTicketsFor(_wallet(1)), want, "free tickets by draws played");
            _settleAt(int256(PX) * 1e6);
        }
    }

    function test_gate_needsAPaidTicketInTheDraw() public {
        _playTo(15);
        assertEq(g.freeTicketsFor(_wallet(1)), 0, "nothing before a paid ticket in this draw");
        uint256[] memory one = new uint256[](1);
        one[0] = PX;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.FreeNotAllowed.selector);
        g.claimFreeTickets(one);
        _buy(1, PX);
        assertEq(g.freeTicketsFor(_wallet(1)), 1, "no more free tickets than paid ones held");
        _buy(1, PX + 1);
        assertEq(g.freeTicketsFor(_wallet(1)), 2);
    }

    function test_gate_onceADrawAndNoMoreThanDue() public {
        _playTo(12);
        _crowd();
        uint256[] memory two = new uint256[](2);
        two[0] = PX; two[1] = PX + 1;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.FreeNotAllowed.selector);
        g.claimFreeTickets(two);                     // one is due at 11 draws played
        _claim(1, 1);
        assertEq(g.freeTicketsFor(_wallet(1)), 0, "claimed this draw");
        uint256[] memory one = new uint256[](1);
        one[0] = PX;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.FreeNotAllowed.selector);
        g.claimFreeTickets(one);
    }

    function test_gate_aFreshWalletPaysTheTicketPriceAndGetsNoFreeTickets() public {
        _playTo(20);
        assertEq(g.quoteTicket(_wallet(500)), g.TICKET_PRICE(), "one price all season");
        _buy(500, PX);
        assertEq(g.freeTicketsFor(_wallet(500)), 0);
        assertEq(g.freeTicketsFor(_wallet(1)), 0, "wallet 1 has not bought in this draw");
    }

    function test_gate_aRefundedDrawDoesNotCount() public {
        _playTo(10);                                 // 9 draws played by the crowd
        for (uint256 i = 1; i <= 16; i++) _buy(i, PX);
        _cancelOpen();                               // under the minimum field: refunded
        assertEq(g.currentDraw(), 10, "the draw reopens");
        _crowd();
        assertEq(g.freeTicketsFor(_wallet(1)), 0, "the refunded draw is not counted");
        _settleAt(int256(PX) * 1e6);
        _crowd();
        assertEq(g.freeTicketsFor(_wallet(1)), 1, "10 draws played");
        _settleAt(int256(PX) * 1e6);
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    function test_gate_aSeasonWithFreeTicketsBalancesAndIsSizedOnPaidTickets() public {
        uint256 freeTotal;
        for (uint256 d = 1; d <= DRAWS; d++) {
            _crowd();
            uint256 pot = g.prizePot();
            for (uint256 i = 1; i <= CROWD; i++) {
                uint256 due = g.freeTicketsFor(_wallet(i));
                if (due > 0) { _claim(i, due); freeTotal += due; }
            }
            assertEq(g.prizePot(), pot, "free tickets bring no money");
            _settleAt(int256(PX + d) * 1e6);
            assertEq(g.lastFieldSize(), 2 * CROWD, "sized on paid tickets");
            _assertBooks();
        }
        assertEq(freeTotal, CROWD * (3 + 2 * 11), "1 a draw for 3 draws, then 2 for 11");
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    /// @dev A claim that would take the draw past its field cap is refused, like a buy.
    function test_gate_aClaimIntoAFullFieldIsRefused() public {
        BullsSettings.Params memory p = _params();
        p.maxField = uint32(2 * CROWD);             // the crowd's two tickets each fill the draw
        g = _deploy(p);
        _start();
        _playTo(11);
        _crowd();
        assertGt(g.freeTicketsFor(_wallet(1)), 0, "qualified");
        uint256[] memory preds = new uint256[](1);
        preds[0] = PX;
        vm.prank(_wallet(1));
        vm.expectRevert(BullsTF.FieldFull.selector);
        g.claimFreeTickets(preds);
    }

    /// @dev Changing a free ticket's pick leaves the wallet's last pick, which a buy passing zero
    ///      reuses, where its last paid ticket put it; changing a paid ticket's pick moves it.
    function test_gate_aFreeTicketsChangedPickIsNotTheLastPick() public {
        _playTo(11);
        _crowd();                                   // wallet 1's last paid pick: PX + CROWD / 2 + 1
        uint256 paidPick = PX + CROWD / 2 + 1;
        _claim(1, 1);
        uint256 freeId = g.ticketCount();
        vm.prank(_wallet(1));
        g.changePick(freeId, PX + 5_000);
        (, , , , uint64 lb, , , ) = g.players(_wallet(1));
        assertEq(lb, paidPick, "a free ticket's change does not move the last pick");
        uint256 paidId = freeId - 1;                // wallet 40's second ticket; find wallet 1's
        for (uint256 id = freeId - 1; id > 0; id--) {
            (address o, , , , , uint64 paid) = g.tickets(id);
            if (o == _wallet(1) && paid > 0) { paidId = id; break; }
        }
        vm.prank(_wallet(1));
        g.changePick(paidId, PX + 7_000);
        (, , , , lb, , , ) = g.players(_wallet(1));
        assertEq(lb, PX + 7_000, "a paid ticket's change does");
    }

    function test_gate_settings() public {
        BullsSettings.Params memory p = _params();
        p.l.freeFrom = 0;                            // a step without a gate
        vm.expectRevert(BullsTF.BadSetting.selector);
        BullsSettings.deploy(p);
        p = _params();
        p.l.freeFrom = uint8(DRAWS);                 // a gate past the season
        vm.expectRevert(BullsTF.BadSetting.selector);
        BullsSettings.deploy(p);
        p = _params();
        p.l.freeMax = 0;                             // a gate with no free tickets
        vm.expectRevert(BullsTF.BadSetting.selector);
        BullsSettings.deploy(p);
    }
}

/// @notice The late-rules invariant campaign, run under the free-ticket gate at one price.
contract InvariantsFreeGateTest is InvariantsLateRulesTest {
    function _rules() internal pure override returns (BullsTF.FreeRules memory l) {
        l.freeMax = 2;
        l.freeFrom = 10;
        l.freeStep = 3;
    }

    function _tweak(BullsSettings.Params memory p) internal pure override {
        p.e.lateMultBps = 10_000;
    }
}

/// @notice The usual-buy cap: free tickets in a draw are at most the wallet's average tickets a draw
///         over the FREE_FROM draws it qualified on (rounded down), fixed from then on, and at
///         most the paid tickets it holds in the draw. Gate 11, up to 20 a draw, no step.
contract UsualBuyTest is Base {
    uint256 internal constant PX = 300_000;

    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.totalDraws = 24;
        p.minField = 34;
        p.maxPerWallet = 20;
        p.e.lateMultBps = 10_000;
        p.l = BullsTF.FreeRules({ freeMax: 20, freeFrom: 11, freeStep: 0 });
    }

    function setUp() public override {
        super.setUp();
        _start();
    }

    function _buyN(uint256 i, uint256 n) internal {
        for (uint256 k; k < n; k++) _buy(i, PX + i * 100 + k);
    }

    /// @dev 40 wallets far from the price keep every draw above the minimum field.
    function _crowd() internal {
        for (uint256 i = 100; i < 140; i++) _buy(i, PX + 5_000 + i);
    }

    function _settle() internal {
        _settleAt(int256(PX) * 1e6);
        _assertBooks();
    }

    function test_usual_smallQualifierBuyingBigLaterGetsItsUsualBuy() public {
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(1, 1); _buyN(2, 5); _settle(); }
        _crowd();
        _buyN(1, 20);                                // qualified on 1 a draw, now buys 20
        _buyN(2, 5);
        assertEq(g.freeTicketsFor(_wallet(1)), 1, "usual buy 1");
        assertEq(g.freeTicketsFor(_wallet(2)), 5, "usual buy 5");
        _settle();
        _crowd();
        _buyN(1, 20);
        _buyN(2, 3);
        assertEq(g.freeTicketsFor(_wallet(1)), 1, "big buys after qualifying do not raise it");
        assertEq(g.freeTicketsFor(_wallet(2)), 3, "no more than the paid tickets held");
        _settle();
    }

    function test_usual_isRoundedDownAndFixedAtQualifying() public {
        // 1, 2, 1, 2 ... over 11 draws: 16 tickets, usual buy 1.
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(3, d % 2 == 0 ? 2 : 1); _settle(); }
        _crowd();
        _buyN(3, 4);
        assertEq(g.freeTicketsFor(_wallet(3)), 1);
        _settle();
        (, , , , , , uint32 qual, ) = g.players(_wallet(3));
        assertEq(qual, 16, "only the qualifying draws count");
    }

    function test_usual_aRefundedQualifyingDrawIsTakenOff() public {
        for (uint256 d = 1; d <= 5; d++) { _crowd(); _buyN(4, 2); _settle(); }
        _buyN(4, 9);                                 // draw 6: 9 tickets, then refunded
        _cancelOpen();
        for (uint256 d = 6; d <= 11; d++) { _crowd(); _buyN(4, 2); _settle(); }
        (, , uint32 played, , , , uint32 qual, ) = g.players(_wallet(4));
        assertEq(played, 11);
        assertEq(qual, 22, "the refunded draw's 9 tickets are not counted");
        _crowd();
        _buyN(4, 5);
        assertEq(g.freeTicketsFor(_wallet(4)), 2);
        _settle();
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    /// @dev The maximum binds below the step and the usual buy: with one more free ticket every
    ///      draw past the gate, a wallet that has played 13 draws would get 3, and has a usual buy
    ///      of 5; the game's maximum of 2 holds it to 2.
    function test_usual_theMaximumCapsTheStepAndAUsualBuyAboveIt() public {
        BullsSettings.Params memory p = _params();
        p.l.freeMax = 2;
        p.l.freeStep = 1;
        g = _deploy(p);
        _start();
        for (uint256 d = 1; d <= 13; d++) { _crowd(); _buyN(6, 5); _settle(); }
        _crowd();
        _buyN(6, 5);
        assertEq(g.freeTicketsFor(_wallet(6)), 2, "held to the maximum, not the step's 3 or the usual buy of 5");
        _settle();
    }

    /// @dev Free tickets are claimed while picks are open, like any ticket: not at or after the
    ///      cutoff.
    function test_usual_noFreeTicketsOncePicksClose() public {
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(7, 1); _settle(); }
        _crowd();
        _buyN(7, 1);
        assertEq(g.freeTicketsFor(_wallet(7)), 1);
        uint256[] memory preds = new uint256[](1);
        preds[0] = PX + 1;
        vm.warp(g.picksCloseAt());
        vm.prank(_wallet(7));
        vm.expectRevert(BullsTF.PicksClosed.selector);
        g.claimFreeTickets(preds);
        vm.warp(g.picksCloseAt() - 1);
        vm.prank(_wallet(7));
        g.claimFreeTickets(preds);
        assertEq(g.freeTicketsIn(g.currentEpoch()), 1, "a second before the cutoff it is accepted");
    }

    function test_usual_winnersAreCountedOnPaidTickets() public {
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(5, 5); _settle(); }
        _crowd();
        _buyN(5, 5);
        uint256[] memory preds = new uint256[](5);
        for (uint256 k; k < 5; k++) preds[k] = PX + 9_000 + k;
        vm.prank(_wallet(5));
        g.claimFreeTickets(preds);
        uint256 ep = g.currentEpoch();
        assertEq(g.freeTicketsIn(ep), 5);
        _settle();
        (, , , uint256 n, , uint256[3] memory ph) = g.epochInfo(ep);
        assertEq(n, 50, "45 paid and 5 free ranked");
        uint256[3] memory c = g.winnerCounts(45);
        uint256 sum;
        for (uint256 id = 1; id <= g.ticketCount(); id++) {
            (, uint32 e_, , , , ) = g.tickets(id);
            if (e_ != ep) continue;
            (uint256 tier, ) = g.tierOf(id);
            if (tier < 3) sum++;
        }
        assertEq(sum, c[0] + c[1] + c[2], "winner places from the 45 paid tickets");
        assertGt(ph[0], 0);
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }
}

/// @notice The late-rules invariant campaign under the shipped rules: one price, a 50% opening,
///         gate 11, free tickets up to 20 a draw held to the usual buy, winners counted on paid
///         tickets.
contract InvariantsShippedRulesTest is InvariantsLateRulesTest {
    function _rules() internal pure override returns (BullsTF.FreeRules memory l) {
        l.freeMax = 20;
        l.freeFrom = 11;
        l.freeStep = 0;
    }

    function _tweak(BullsSettings.Params memory p) internal pure override {
        p.e.lateMultBps = 10_000;
        p.openingBps = 5_000;
    }
}
