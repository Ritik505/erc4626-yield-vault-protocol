// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Constants
/// @notice Shared protocol constants used across accounting and validation modules.
library Constants {
    uint256 internal constant BPS = 10_000;
    uint256 internal constant WAD = 1e18;
    uint256 internal constant MINIMUM_LIQUIDITY = 1_000;
    uint256 internal constant MAX_FEE_BPS = 2_000;
}
