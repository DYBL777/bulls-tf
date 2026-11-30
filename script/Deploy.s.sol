// SPDX-License-Identifier: BUSL-1.1
// Licensed under the Business Source License 1.1.
// Change Date: 1 February 2030. On the Change Date, available under MIT.

pragma solidity 0.8.24;

import {Script} from "forge-std/Script.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "./BullsSettings.sol";
import {SeasonArcCopy} from "./SeasonArcCopy.sol";

/**
 * @notice Deploys BullsETHtf on Base, BullsBTCtf on Arbitrum One or the BullsETHtf demo on Base
 *         Sepolia, chosen by chain id, with the settings in BullsSettings. SeasonArc is an
 *         external library: the game is linked to the shipping copy's address (foundry.toml), and
 *         the shipping copy is placed there in the same broadcast if the chain does not have it
 *         yet (SeasonArcCopy).
 *
 *         Reads BENEFICIARY from the environment. Does not start the game: the owner calls
 *         startGame with the first slot once the deployment is checked. The deploying key is
 *         the owner; hand ownership on with transferOwnership and acceptOwnership.
 *
 * @dev    THE BUILD IS CHECKED before anything is sent: the recorded SeasonArc must carry the
 *         pinned instructions and land at the address the game is linked to, and the game must be
 *         linked to it. SeasonArc's compiled code is not used: the same source can compile to
 *         different code depending on what else forge compiled with it (SeasonArcCopy).
 *         SEASON_ARC_INSTRUCTIONS is the hash of the library's instructions built with the
 *         shipping settings, without the compiler's metadata trailer, which records file paths
 *         and remappings and so differs between machines while the instructions do not.
 *
 *         THE LINK IS CHECKED after deploying: SeasonArc's code at its address must carry the
 *         pinned instructions, and the game must be linked to that address. Forge simulates the
 *         whole script before it sends anything, so a failed check stops the deployment first.
 */
contract Deploy is Script {
    /// @notice keccak256 of SeasonArc's runtime code built with the shipping settings (paris,
    ///         via-IR, optimizer at 1 run), the metadata trailer left off: 1,257 of its 1,310
    ///         bytes. A SeasonArc release that changes only comments or tests keeps it; it is
    ///         checked against the recorded copy in SeasonArcCopy.
    bytes32 public constant SEASON_ARC_INSTRUCTIONS =
        0xc4f7e21e0da4c59421372ffc0770135c73369dd7d2498c115b6a0281c0b6b2fb;

    function run() external returns (BullsTF g) {
        address beneficiary = vm.envAddress("BENEFICIARY");
        BullsSettings.Params memory p;
        string memory want;
        if (block.chainid == 8453) {
            p = BullsSettings.ethBase(beneficiary);
            want = "ETH / USD";
        } else if (block.chainid == 42161) {
            p = BullsSettings.btcArbitrum(beneficiary);
            want = "BTC / USD";
        } else if (block.chainid == 84532) {
            p = BullsSettings.ethBaseSepoliaDemo(beneficiary);
            want = "ETH / USD";
        } else {
            revert("Deploy: no shipped settings for this chain");
        }
        // The feed is fixed for the life of the contract, so check it is the one intended.
        string memory desc = abi.decode(
            _read(p.priceFeed, abi.encodeCall(AggregatorV3Interface.description, ())), (string)
        );
        require(keccak256(bytes(desc)) == keccak256(bytes(want)), "Deploy: wrong feed");
        uint8 dec = abi.decode(_read(p.priceFeed, abi.encodeCall(AggregatorV3Interface.decimals, ())), (uint8));
        require(dec == 8, "Deploy: feed decimals");
        if (p.sequencerFeed != address(0)) {
            (, int256 up, , , ) = abi.decode(
                _read(p.sequencerFeed, abi.encodeCall(AggregatorV3Interface.latestRoundData, ())),
                (uint80, int256, uint256, uint256, uint80)
            );
            require(up == 0, "Deploy: sequencer reports down");
        }

        _checkBuild();
        vm.startBroadcast();
        g = BullsSettings.deploy(p);
        vm.stopBroadcast();
        _checkLink(address(g));
    }

    /// @notice Reads `target` with `data`. Against a live chain the node runs the call (eth_call),
    ///         not forge's local EVM: the local EVM follows this build's evm_version (paris), and
    ///         some of Chainlink's current feed code uses instructions newer than paris (Base's
    ///         ETH / USD aggregator does), which the local EVM refuses with NotActivated. With no
    ///         chain behind the script (the tests), the call runs locally.
    function _read(address target, bytes memory data) internal virtual returns (bytes memory) {
        try vm.activeFork() returns (uint256) {
            string memory params = string.concat(
                '[{"to":"', vm.toString(target), '","data":"', vm.toString(data), '"},"latest"]'
            );
            return vm.rpc("eth_call", params);
        } catch {
            (bool ok, bytes memory ret) = target.staticcall(data);
            require(ok, "Deploy: a pre-flight read failed");
            return ret;
        }
    }

    /// @notice Where the recorded SeasonArc lands: the CREATE2 deployer, a zero salt, its
    ///         creation code.
    function seasonArcAddress() public pure returns (address) {
        return vm.computeCreate2Address(bytes32(0), keccak256(SeasonArcCopy.INIT), CREATE2_FACTORY);
    }

    /// @notice The instruction hash of the recorded SeasonArc's runtime code, found by running
    ///         its creation code here, outside any broadcast.
    function seasonArcInstructions() public returns (bytes32) {
        bytes memory init = SeasonArcCopy.INIT;
        address placed;
        assembly ("memory-safe") { placed := create(0, add(init, 32), mload(init)) }
        require(placed != address(0), "Deploy: SeasonArc's creation code failed");
        return instructionHash(placed.code);
    }

    /// @notice keccak256 of `code` with the compiler's metadata trailer left off. Solidity ends
    ///         runtime code with a CBOR block and, in the last two bytes, that block's length.
    /// @dev    Code too short to carry the length, or whose length field does not fit, hashes
    ///         whole, so it fails the pin rather than being trimmed by a guess.
    function instructionHash(bytes memory code) public pure returns (bytes32 h) {
        uint256 n = code.length;
        uint256 len = n;
        if (n >= 2) {
            uint256 tail = ((uint256(uint8(code[n - 2])) << 8) | uint256(uint8(code[n - 1]))) + 2;
            if (tail <= n) len = n - tail;
        }
        assembly ("memory-safe") { h := keccak256(add(code, 32), len) }
    }

    /// @notice Reverts unless the recorded SeasonArc carries the pinned instructions and lands at
    ///         the address the game is linked to, the game's build is linked to it, and any code
    ///         already at that address is the shipping build.
    function _checkBuild() internal virtual {
        require(
            seasonArcInstructions() == SEASON_ARC_INSTRUCTIONS,
            "Deploy: the recorded SeasonArc does not carry the pinned instructions"
        );
        require(seasonArcAddress() == SeasonArcCopy.ADDRESS, "Deploy: the recorded SeasonArc lands elsewhere");
        require(
            links(vm.getDeployedCode("BullsTF.sol:BullsTF"), SeasonArcCopy.ADDRESS),
            "Deploy: the game is not linked to the shipping SeasonArc; keep foundry.toml's libraries line"
        );
        // Code already at the address is what the game will call: refuse it before anything is
        // sent unless it is the shipping build.
        if (SeasonArcCopy.ADDRESS.code.length > 0) {
            require(
                instructionHash(SeasonArcCopy.ADDRESS.code) == SEASON_ARC_INSTRUCTIONS,
                "Deploy: the code already at SeasonArc's address is not the shipping build"
            );
        }
    }

    /// @notice Reverts unless SeasonArc's code at its address carries the pinned instructions and
    ///         `game` is linked to it.
    function _checkLink(address game) internal view virtual {
        address arc = SeasonArcCopy.ADDRESS;
        require(arc.code.length > 0, "Deploy: SeasonArc is not at its address");
        require(
            instructionHash(arc.code) == SEASON_ARC_INSTRUCTIONS,
            "Deploy: SeasonArc's code is not the shipping build"
        );
        require(links(game.code, arc), "Deploy: the game is not linked to the shipping SeasonArc");
    }

    /// @notice Whether `code` holds `target` as a 20-byte address, which is how a linked
    ///         library's address appears in the code that calls it.
    function links(bytes memory code, address target) public pure returns (bool) {
        bytes20 t = bytes20(target);
        for (uint256 i; i + 20 <= code.length; i++) {
            bytes20 w;
            assembly ("memory-safe") { w := mload(add(add(code, 32), i)) }
            if (w == t) return true;
        }
        return false;
    }
}
