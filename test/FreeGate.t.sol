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
        p.l = _rules();
    }

    function setUp() public override {
        super.setUp();
        _start();
    }

    function _crowd() internal {
        for (uint256 i = 1; i <= CROWD; i++) { _buy(i, PX - CROWD / 2 + i); _buy(i, PX + CROWD / 2 + i); }
    }

    function _freeNow() internal view returns (uint256) {
        return g.freeTicketsIn(g.currentEpoch());
    }

    function _playTo(uint256 draw) internal {
        while (g.currentDraw() < draw) {
            _crowd();
            _settleAt(int256(PX) * 1e6);
            _assertBooks();
        }
    }

    /// @dev Free tickets now come with the buy: the crowd's two buys a draw carry them.
    function test_gate_opensAtTheGateRisesByStepAndStopsAtTheMax() public {
        for (uint256 d = 1; d <= DRAWS; d++) {
            assertEq(g.currentDraw(), d);
            _crowd();
            uint256 played = d - 1;
            uint256 want = played < 10 ? 0 : played < 13 ? 1 : 2;
            assertEq(_freeNow(), CROWD * want, "free tickets by draws played, issued with the buys");
            assertEq(g.freeTicketsFor(_wallet(1)), 0, "nothing left to take");
            _settleAt(int256(PX) * 1e6);
        }
    }

    function test_gate_needsAPaidTicketInTheDraw() public {
        _playTo(15);
        assertEq(g.freeTicketsFor(_wallet(1)), 0, "nothing before a paid ticket in this draw");
        _buy(1, PX);
        assertEq(_freeNow(), 1, "one free ticket with the first paid one");
        _buy(1, PX + 1);
        assertEq(_freeNow(), 2, "and one with the second, up to the paid tickets held");
        _buy(1, PX + 2);
        assertEq(_freeNow(), 2, "no more than the maximum of 2");
    }

    function test_gate_noMoreThanDue() public {
        _playTo(12);
        _crowd();                     // one is due at 11 draws played
        assertEq(_freeNow(), CROWD, "one each, though each bought two");
        _buy(1, PX);
        assertEq(_freeNow(), CROWD, "a third buy brings none");
    }

    function test_gate_aFreshWalletPaysTheTicketPriceAndGetsNoFreeTickets() public {
        _playTo(20);
        assertEq(g.quoteTicket(_wallet(500)), g.TICKET_PRICE(), "one price all season");
        _buy(500, PX);
        assertEq(_freeNow(), 0);
        assertEq(g.freeTicketsFor(_wallet(1)), 0, "wallet 1 has not bought in this draw");
    }

    function test_gate_aRefundedDrawDoesNotCount() public {
        _playTo(10);                                 // 9 draws played by the crowd
        for (uint256 i = 1; i <= 16; i++) _buy(i, PX);
        _cancelOpen();                               // under the minimum field: refunded
        assertEq(g.currentDraw(), 10, "the draw reopens");
        _crowd();
        assertEq(_freeNow(), 0, "the refunded draw is not counted");
        _settleAt(int256(PX) * 1e6);
        _crowd();
        assertEq(_freeNow(), CROWD, "10 draws played");
        _settleAt(int256(PX) * 1e6);
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    function test_gate_aSeasonWithFreeTicketsBalancesAndIsSizedOnPaidTickets() public {
        uint256 freeTotal;
        for (uint256 d = 1; d <= DRAWS; d++) {
            _crowd();
            freeTotal += _freeNow();
            _settleAt(int256(PX + d) * 1e6);
            assertEq(g.lastFieldSize(), 2 * CROWD, "sized on paid tickets");
            _assertBooks();
        }
        assertEq(freeTotal, CROWD * (3 + 2 * 11), "1 a draw for 3 draws, then 2 for 11");
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.ENDED));
        _settleIds(1, g.ticketCount());
        _assertBooks();
    }

    function test_gate_freeTicketsBringNoMoney() public {
        _playTo(12);
        uint256 pot = g.prizePot();
        _buy(1, PX);
        assertEq(_freeNow(), 1);
        assertEq(g.prizePot() - pot, g.TICKET_PRICE() - g.TICKET_PRICE() * g.TREASURY_BPS() / 10_000, "the paid ticket's share only");
    }

    /// @dev A free ticket that would pass the field cap is not issued; the paid buy still goes in.
    function test_gate_aFreeTicketPastAFullFieldIsSkipped() public {
        BullsSettings.Params memory p = _params();
        p.maxField = 200;
        g = _deploy(p);
        _start();
        _playTo(11);
        for (uint256 i; i < 199; i++) _buy(600 + i / 20, PX + i);   // fresh wallets: no free tickets
        assertEq(_openTickets(), 199);
        _buy(1, PX);                                                // wallet 1 is due one
        assertEq(_openTickets(), 200, "the paid ticket takes the last place");
        assertEq(_freeNow(), 0, "the free one is skipped");
    }

    /// @dev A free ticket defaults to the paid ticket's pick, or takes its own; either way the
    ///      wallet's last pick stays where its paid ticket put it.
    function test_gate_aFreeTicketTakesItsOwnPickOrThePaidOne() public {
        _playTo(11);
        (uint256 id, uint256 fid) = _tbfAs(_wallet(1), PX + 3, PX + 5_000);
        assertEq(fid, id + 1, "the free ticket sits right after the paid one");
        assertEq(g.pickOf(fid), PX + 5_000, "its own pick");
        (, , , , uint32 lb, , , , ) = g.players(_wallet(1));
        assertEq(lb, PX + 3, "the last pick is the paid ticket's");
        usdc.mint(_wallet(2), g.TICKET_PRICE());
        (id, fid) = _tbfAs(_wallet(2), PX + 4, 0);
        assertEq(g.pickOf(fid), PX + 4, "default: the paid ticket's pick");
    }

    function _tbfAs(address w, uint256 pred, uint256 freePred) internal returns (uint256 id, uint256 fid) {
        usdc.mint(w, g.TICKET_PRICE());
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        vm.prank(w);
        (id, fid) = _tbf(pred, freePred);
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

    // ── A paid ticket bought in the open by a wallet past the gate ────────────

    /// @dev Its free ticket sealed apart stays sealed until opened, and is counted and filed once.
    function test_anOpenBuyLeavesItsSeparatelySealedFreeTicketSealed() public {
        _playTo(11);
        address w = _wallet(1);
        usdc.mint(w, g.TICKET_PRICE());
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        uint256 freePick = PX + 5_000;
        bytes32 fsecret = keccak256("apart");
        bytes32 fseal = keccak256(abi.encode(w, freePick, fsecret));
        uint256 ep = g.currentEpoch();
        uint256 before = g.revealedIn(ep);

        vm.prank(w);
        uint256 id = g.buyTicket(ep, bytes32(0), "", fseal, "");
        uint256 fid = id + 1;
        assertEq(g.ticketCount(), fid, "the buy brought a free ticket");
        assertGt(g.pickOf(id), 0, "the paid ticket is in the open");
        assertEq(g.pickOf(fid), 0, "the free ticket is sealed until it is opened");
        assertEq(g.revealedIn(ep), before + 1, "only the paid ticket counts as opened");

        _openAs(w, fid, freePick, fsecret);
        assertEq(g.pickOf(fid), freePick, "the free ticket opens to its own pick");
        assertEq(g.revealedIn(ep), before + 2, "each ticket counted once");
        assertEq(g.bucketSize(ep, freePick), 1, "filed once, in its own bucket");
    }

    /// @dev With no seal of its own, the free ticket is in the open on the paid ticket's pick.
    function test_anOpenBuyPutsItsFreeTicketInTheOpenOnThePaidPick() public {
        _playTo(11);
        address w = _wallet(1);
        usdc.mint(w, g.TICKET_PRICE());
        vm.prank(w);
        usdc.approve(address(g), type(uint256).max);
        (, , , , uint32 last, , , , ) = g.players(w);
        assertGt(last, 0, "the wallet has an opened paid pick to reuse");
        uint256 ep = g.currentEpoch();
        uint256 before = g.revealedIn(ep);
        uint256 inBucket = g.bucketSize(ep, last);

        vm.prank(w);
        uint256 id = g.buyTicket(ep, bytes32(0), "", bytes32(0), "");
        uint256 fid = id + 1;
        assertEq(g.ticketCount(), fid, "the buy brought a free ticket");
        assertEq(g.pickOf(id), last, "the paid ticket is in the open on the last pick");
        assertEq(g.pickOf(fid), last, "and so is the free ticket");
        assertEq(g.revealedIn(ep), before + 2, "both count as opened");
        assertEq(g.bucketSize(ep, last), inBucket + 2, "both filed in that bucket");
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
    }
}

/// @notice The usual-buy cap: free tickets in a draw are at most the wallet's average tickets a draw
///         over the FREE_FROM draws it qualified on (rounded down), fixed from then on; a buy brings
///         at most one, so never more than the paid tickets held. Gate 11, up to 20 a draw, no step.
contract UsualBuyTest is Base {
    uint256 internal constant PX = 300_000;

    function _params() internal view override returns (BullsSettings.Params memory p) {
        p = super._params();
        p.totalDraws = 24;
        p.minField = 34;
        p.maxPerWallet = 20;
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

    /// @dev Free tickets wallet `i` holds in the open draw.
    function _freeOf(uint256 i) internal view returns (uint256 n) {
        uint256 ep = g.currentEpoch();
        for (uint256 id = g.ticketCount(); id > 0; id--) {
            (address o, uint32 e_, , uint64 paid) = g.tickets(id);
            if (e_ != ep) break;
            if (o == _wallet(i) && paid == 0) n++;
        }
    }

    function test_usual_smallQualifierBuyingBigLaterGetsItsUsualBuy() public {
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(1, 1); _buyN(2, 5); _settle(); }
        _crowd();
        _buyN(1, 20);                                // qualified on 1 a draw, now buys 20
        _buyN(2, 5);
        assertEq(_freeOf(1), 1, "usual buy 1");
        assertEq(_freeOf(2), 5, "usual buy 5");
        _settle();
        _crowd();
        _buyN(1, 20);
        _buyN(2, 3);
        assertEq(_freeOf(1), 1, "big buys after qualifying do not raise it");
        assertEq(_freeOf(2), 3, "no more than the paid tickets held");
        _settle();
    }

    function test_usual_isRoundedDownAndFixedAtQualifying() public {
        // 1, 2, 1, 2 ... over 11 draws: 16 tickets, usual buy 1.
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(3, d % 2 == 0 ? 2 : 1); _settle(); }
        _crowd();
        _buyN(3, 4);
        assertEq(_freeOf(3), 1);
        _settle();
        (, , , , , , , uint32 qual, ) = g.players(_wallet(3));
        assertEq(qual, 16, "only the qualifying draws count");
    }

    function test_usual_aRefundedQualifyingDrawIsTakenOff() public {
        for (uint256 d = 1; d <= 5; d++) { _crowd(); _buyN(4, 2); _settle(); }
        _buyN(4, 9);                                 // draw 6: 9 tickets, then refunded
        _cancelOpen();
        for (uint256 d = 6; d <= 11; d++) { _crowd(); _buyN(4, 2); _settle(); }
        (, , uint32 played, , , , , uint32 qual, ) = g.players(_wallet(4));
        assertEq(played, 11);
        assertEq(qual, 22, "the refunded draw's 9 tickets are not counted");
        _crowd();
        _buyN(4, 5);
        assertEq(_freeOf(4), 2);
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
        assertEq(_freeOf(6), 2, "held to the maximum, not the step's 3 or the usual buy of 5");
        _settle();
    }

    /// @dev Free tickets come with a buy, so none once picks close: the buy itself is refused.
    function test_usual_noFreeTicketsOncePicksClose() public {
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(7, 1); _settle(); }
        _crowd();
        vm.warp(g.picksCloseAt() - 1);
        _buyN(7, 1);
        assertEq(_freeOf(7), 1, "a second before the cutoff it comes with the buy");
        vm.warp(g.picksCloseAt());
        usdc.mint(_wallet(7), g.TICKET_PRICE());
        vm.prank(_wallet(7));
        vm.expectRevert(BullsTF.PicksClosed.selector);
        _tb(PX + 1);
    }

    function test_usual_winnersAreCountedOnPaidTickets() public {
        for (uint256 d = 1; d <= 11; d++) { _crowd(); _buyN(5, 5); _settle(); }
        _crowd();
        _buyN(5, 5);
        uint256 ep = g.currentEpoch();
        assertEq(_freeOf(5), 5);
        uint256 free = g.freeTicketsIn(ep);
        _settle();
        (, , , uint256 n, , uint256[3] memory ph) = g.epochInfo(ep);
        assertEq(n, 45 + free, "45 paid and the free ones ranked");
        uint256[3] memory c = g.winnerCounts(45);
        uint256 sum;
        for (uint256 id = 1; id <= g.ticketCount(); id++) {
            (, uint32 e_, , ) = g.tickets(id);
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
        p.openingBps = 5_000;
    }
}
