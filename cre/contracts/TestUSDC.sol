// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/**
 * @notice A six-decimal test token that anyone can mint, for a fast season on a test network.
 *         Circle's test USDC is limited to 20 tokens per address every two hours, which cannot
 *         fill even the smallest field the game will run (34 tickets) draw after draw.
 *
 * @dev    TEST NETWORKS ONLY. `mint` has no access control, so the token is worth nothing by
 *         design.
 */
contract TestUSDC is ERC20 {
    constructor() ERC20("Bulls test USDC", "tUSDC") {}

    function decimals() public pure override returns (uint8) { return 6; }

    /// @notice Mints `amount` to `to`. Open to anyone.
    function mint(address to, uint256 amount) external { _mint(to, amount); }
}
