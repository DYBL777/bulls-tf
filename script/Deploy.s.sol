// SPDX-License-Identifier: BUSL-1.1
// Licensed under the Business Source License 1.1.
// Change Date: 1 February 2030. On the Change Date, available under MIT.

pragma solidity 0.8.24;

import {Script} from "forge-std/Script.sol";
import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {BullsTF} from "../src/BullsTF.sol";
import {BullsSettings} from "./BullsSettings.sol";

/**
 * @notice Deploys BullsETHtf on Base, BullsBTCtf on Arbitrum One or the BullsETHtf demo on Base
 *         Sepolia, chosen by chain id, with the settings in BullsSettings. SeasonArc is an
 *         external library, so forge deploys it in the same broadcast and links it.
 *
 *         Reads BENEFICIARY from the environment. Does not start the game: the owner calls
 *         startGame with the first slot once the deployment is checked. The deploying key is
 *         the owner; hand ownership on with transferOwnership and acceptOwnership.
 *
 * @dev    THE LINK IS CHECKED after deploying: SeasonArc must be where this build places it
 *         (forge places an unlinked library through the deterministic CREATE2 deployer with a
 *         zero salt) and the game must be linked to that address. Forge simulates the whole
 *         script before it sends anything, so a failed check stops the deployment first.
 */
contract Deploy is Script {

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
        AggregatorV3Interface feed = AggregatorV3Interface(p.priceFeed);
        require(keccak256(bytes(feed.description())) == keccak256(bytes(want)), "Deploy: wrong feed");
        require(feed.decimals() == 8, "Deploy: feed decimals");
        if (p.sequencerFeed != address(0)) {
            (, int256 up, , , ) = AggregatorV3Interface(p.sequencerFeed).latestRoundData();
            require(up == 0, "Deploy: sequencer reports down");
        }

        vm.startBroadcast();
        g = BullsSettings.deploy(p);
        vm.stopBroadcast();
        _checkLink(address(g));
    }

    /// @notice Where this build places SeasonArc.
    function seasonArcAddress() public view returns (address) {
        return vm.computeCreate2Address(
            bytes32(0), keccak256(vm.getCode("SeasonArc.sol:SeasonArc")), CREATE2_FACTORY
        );
    }

    /// @notice Reverts unless SeasonArc is where this build places it and `game` is linked to it.
    function _checkLink(address game) internal view virtual {
        address arc = seasonArcAddress();
        require(arc.code.length > 0, "Deploy: SeasonArc is not where this build places it");
        require(links(game.code, arc), "Deploy: the game is not linked to this build's SeasonArc");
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
