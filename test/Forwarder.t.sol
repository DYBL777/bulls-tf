// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Base} from "./Base.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsKeeperReceiver} from "../cre/contracts/BullsKeeperReceiver.sol";
import {KeystoneForwarder as Forwarder} from "./vendor/chainlink-1.3.0/keystone/KeystoneForwarder.sol";
import {IRouter} from "./vendor/chainlink-1.3.0/keystone/interfaces/IRouter.sol";
import {KeystoneForwarder as OldForwarder} from "@chainlink/contracts/src/v0.8/keystone/KeystoneForwarder.sol";
import {IRouter as OldRouter} from "@chainlink/contracts/src/v0.8/keystone/interfaces/IRouter.sol";

/**
 * @notice The CRE receiver behind Chainlink's own forwarder contract rather than a pretend one:
 *         signed reports, the real metadata layout, the receiver check and the gas the forwarder
 *         adds.
 *
 *         TWO FORWARDER VERSIONS. `test/vendor/chainlink-1.3.0` holds Chainlink's KeystoneForwarder
 *         and the nine files it imports, unmodified from Chainlink's contracts package 1.3.0
 *         (MIT). It asks a receiver for ERC-165 support before delivering, and its logic is the
 *         same as in 1.5.0, the latest release, apart from formatting, import paths and its
 *         version string. The 1.2.0 forwarder this repository installs does not ask. Which version is live on a given
 *         network was not checked here, so the receiver is tested against both.
 *
 *         WHAT THIS DOES NOT SHOW. The signers here are test keys standing in for a Chainlink
 *         network; nothing here runs the CRE simulator or a deployed workflow.
 */
contract ForwarderTest is Base {
    uint32 internal constant DON = 0x01020304;
    uint32 internal constant CONFIG = 1;
    uint8 internal constant F = 1;
    bytes32 internal constant WORKFLOW_ID = keccak256("bulls-keeper");
    bytes10 internal constant WORKFLOW_NAME = bytes10("bullskeep0");
    address internal constant WORKFLOW_OWNER = address(0xB0B);
    bytes2 internal constant REPORT_ID = 0x0001;
    address internal constant TRANSMITTER = address(50);
    uint256 internal constant GAS = 10_000_000;

    Forwarder internal fwd;
    OldForwarder internal oldFwd;
    BullsKeeperReceiver internal r;
    uint256[4] internal keys = [uint256(11), 12, 13, 14];
    uint256 internal runs;

    function setUp() public override {
        super.setUp();
        address[] memory signers = new address[](4);
        for (uint256 i; i < 4; i++) signers[i] = vm.addr(keys[i]);
        fwd = new Forwarder();
        fwd.setConfig(DON, CONFIG, F, signers);
        oldFwd = new OldForwarder();
        oldFwd.setConfig(DON, CONFIG, F, signers);
        r = new BullsKeeperReceiver(g, address(fwd));
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    /// @dev A report as a Chainlink network signs it: the forwarder's header, the 64 bytes of
    ///      metadata the receiver is handed, then the workflow's payload.
    function _signed(bytes32 id, address wfOwner, bytes memory payload)
        internal
        returns (bytes memory raw, bytes memory ctx, bytes[] memory sigs, bytes32 runId)
    {
        runId = bytes32(++runs);
        raw = abi.encodePacked(
            uint8(1), runId, uint32(vm.getBlockTimestamp()), DON, CONFIG, id, WORKFLOW_NAME, wfOwner, REPORT_ID, payload
        );
        ctx = new bytes(96);
        sigs = new bytes[](F + 1);
        for (uint256 i; i < F + 1; i++) {
            (uint8 v, bytes32 rr, bytes32 s) = vm.sign(keys[i], keccak256(abi.encodePacked(keccak256(raw), ctx)));
            sigs[i] = bytes.concat(rr, s, bytes1(v - 27));
        }
    }

    function _payload(BullsKeeperReceiver.Action a, uint256 arg) internal view returns (bytes memory) {
        return abi.encode(block.chainid, uint8(a), arg);
    }

    function _deliver(address to, bytes32 id, address wfOwner, bytes memory payload)
        internal
        returns (IRouter.TransmissionState state, uint256 gasUsed)
    {
        (bytes memory raw, bytes memory ctx, bytes[] memory sigs, bytes32 runId) = _signed(id, wfOwner, payload);
        vm.prank(TRANSMITTER);
        uint256 before_ = gasleft();
        fwd.report{gas: GAS}(to, raw, ctx, sigs);
        gasUsed = before_ - gasleft();
        state = fwd.getTransmissionInfo(to, runId, REPORT_ID).state;
    }

    function _send(BullsKeeperReceiver.Action a, uint256 arg) internal returns (IRouter.TransmissionState state) {
        (state, ) = _deliver(address(r), WORKFLOW_ID, WORKFLOW_OWNER, _payload(a, arg));
    }

    /// @dev Opens the first draw, fills it (the first tenth predicting the price) and moves to
    ///      the slot with a round there.
    function _fieldAtSlot(uint256 n) internal returns (uint80 rid) {
        _start();
        for (uint256 i; i < n; i++) _buy(i, i < n / 10 ? 300_000 : 310_000 + (i % 50));
        uint256 slot = _slot();
        if (vm.getBlockTimestamp() < slot) vm.warp(slot);
        rid = feed.push(P0, vm.getBlockTimestamp());
    }

    // ── Delivery ──────────────────────────────────────────────────────────────

    function test_aDrawRunsToTheEndThroughChainlinksForwarder() public {
        uint80 rid = _fieldAtSlot(1_000);
        assertEq(uint8(_send(BullsKeeperReceiver.Action.SETTLE, rid)), uint8(IRouter.TransmissionState.SUCCEEDED));
        uint256 reports;
        while (true) {
            (BullsKeeperReceiver.Action a, , , , ) = r.nextAction();
            if (a == BullsKeeperReceiver.Action.NONE) break;
            assertEq(uint8(_send(a, 0)), uint8(IRouter.TransmissionState.SUCCEEDED));
            require(++reports < 500, "draw does not finish");
        }
        (, BullsTF.Status st, , , , ) = g.epochInfo(1);
        assertEq(uint8(st), uint8(BullsTF.Status.RESOLVED));
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN), "the next draw is open");
        _assertBooks();
    }

    function test_theReceiverIsHandedSixtyFourBytesOfMetadata() public {
        MetadataProbe p = new MetadataProbe();
        _deliver(address(p), WORKFLOW_ID, WORKFLOW_OWNER, "");
        assertEq(p.length(), 64, "ID 32, name 10, owner 20, report id 2");
        assertEq(p.id(), WORKFLOW_ID);
        assertEq(p.wfOwner(), WORKFLOW_OWNER);
    }

    function test_theWorkflowPinsReadTheRealMetadata() public {
        r.setExpectedWorkflowOwner(WORKFLOW_OWNER);
        r.setExpectedWorkflowId(WORKFLOW_ID);
        uint80 rid = _fieldAtSlot(100);
        bytes memory p = _payload(BullsKeeperReceiver.Action.SETTLE, rid);

        (IRouter.TransmissionState st, ) = _deliver(address(r), WORKFLOW_ID, address(0xBAD), p);
        assertEq(uint8(st), uint8(IRouter.TransmissionState.FAILED), "another owner's workflow");
        (st, ) = _deliver(address(r), keccak256("another workflow"), WORKFLOW_OWNER, p);
        assertEq(uint8(st), uint8(IRouter.TransmissionState.FAILED), "another workflow ID");
        assertEq(uint8(g.phase()), uint8(BullsTF.Phase.OPEN));
        assertEq(g.currentEpoch(), 1, "the game is untouched");

        (st, ) = _deliver(address(r), WORKFLOW_ID, WORKFLOW_OWNER, p);
        assertEq(uint8(st), uint8(IRouter.TransmissionState.SUCCEEDED), "our workflow");
        (, BullsTF.Status s1, , , , ) = g.epochInfo(1);
        assertTrue(s1 != BullsTF.Status.OPEN, "the draw settled");
    }

    function test_theForwarderRefusesAReceiverThatDoesNotDeclareItself() public {
        NoErc165Receiver plain = new NoErc165Receiver();
        (IRouter.TransmissionState st, ) = _deliver(address(plain), WORKFLOW_ID, WORKFLOW_OWNER, "");
        assertEq(uint8(st), uint8(IRouter.TransmissionState.INVALID_RECEIVER));
        assertEq(plain.calls(), 0, "onReport never ran");
    }

    function test_theForwarderWillNotDeliverTheSameReportTwice() public {
        uint80 rid = _fieldAtSlot(100);
        (bytes memory raw, bytes memory ctx, bytes[] memory sigs, bytes32 runId) =
            _signed(WORKFLOW_ID, WORKFLOW_OWNER, _payload(BullsKeeperReceiver.Action.SETTLE, rid));
        vm.prank(TRANSMITTER);
        fwd.report{gas: GAS}(address(r), raw, ctx, sigs);
        bytes32 tid = fwd.getTransmissionId(address(r), runId, REPORT_ID);
        vm.prank(TRANSMITTER);
        vm.expectRevert(abi.encodeWithSelector(IRouter.AlreadyAttempted.selector, tid));
        fwd.report{gas: GAS}(address(r), raw, ctx, sigs);
    }

    function test_theOlderForwarderDeliversToo() public {
        BullsKeeperReceiver r2 = new BullsKeeperReceiver(g, address(oldFwd));
        uint80 rid = _fieldAtSlot(100);
        (bytes memory raw, bytes memory ctx, bytes[] memory sigs, bytes32 runId) =
            _signed(WORKFLOW_ID, WORKFLOW_OWNER, _payload(BullsKeeperReceiver.Action.SETTLE, rid));
        vm.prank(TRANSMITTER);
        oldFwd.report(address(r2), raw, ctx, sigs);
        assertEq(
            uint8(oldFwd.getTransmissionState(address(r2), runId, REPORT_ID)), uint8(OldRouter.TransmissionState.SUCCEEDED)
        );
        (, BullsTF.Status s1, , , , ) = g.epochInfo(1);
        assertTrue(s1 != BullsTF.Status.OPEN, "the draw settled");
    }

    // ── Cost ──────────────────────────────────────────────────────────────────

    /// @dev The worst credit report (every ticket in the scan a winner), sent through the forwarder
    ///      with the contracts' storage marked cold, as it is in a transaction of its own. Held to
    ///      the workflow's 6,000,000 credit limit on the shipping settings; CRE's own limit is
    ///      10,000,000.
    function test_theWorstCreditReportFitsThroughTheForwarder() public {
        _start();
        for (uint256 i; i < 1_000; i++) _buy(i, i < 100 ? 300_000 : 310_000 + (i % 50));
        uint256 slot = _slot();
        vm.warp(slot);
        uint80 rid = feed.push(P0, vm.getBlockTimestamp());
        _send(BullsKeeperReceiver.Action.SETTLE, rid);
        (BullsKeeperReceiver.Action a, , , , ) = r.nextAction();
        while (a == BullsKeeperReceiver.Action.CONTINUE) {
            _send(a, 0);
            (a, , , , ) = r.nextAction();
        }
        assertEq(uint8(a), uint8(BullsKeeperReceiver.Action.CREDIT));
        vm.cool(address(g));
        vm.cool(address(r));
        vm.cool(address(fwd));
        vm.cool(address(usdc));
        vm.cool(address(feed));
        (IRouter.TransmissionState st, uint256 used) =
            _deliver(address(r), WORKFLOW_ID, WORKFLOW_OWNER, _payload(BullsKeeperReceiver.Action.CREDIT, 0));
        emit log_named_uint("forwarder gas for a credit report of 100 winners, storage cold", used);
        assertEq(uint8(st), uint8(IRouter.TransmissionState.SUCCEEDED));
        assertLt(used, GAS);
        if (_shipping()) assertLt(used, 6_000_000, "inside the workflow's credit limit");
        for (uint256 id = 1; id <= 100; id++) {
            (, , , bool settled, , ) = g.tickets(id);
            assertTrue(settled);
        }
    }
}

/// @dev Records what the forwarder hands a receiver.
contract MetadataProbe {
    uint256 public length;
    bytes32 public id;
    address public wfOwner;

    function onReport(bytes calldata metadata, bytes calldata) external {
        length = metadata.length;
        id = bytes32(metadata[0:32]);
        wfOwner = address(bytes20(metadata[42:62]));
    }

    function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
        return interfaceId == 0x805f2132 || interfaceId == 0x01ffc9a7; // IReceiver, IERC165
    }
}

/// @dev Has onReport but does not answer the ERC-165 question.
contract NoErc165Receiver {
    uint256 public calls;

    function onReport(bytes calldata, bytes calldata) external {
        calls++;
    }
}
