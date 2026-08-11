// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Constants} from "./Constants.sol";
import {MathLib} from "./MathLib.sol";

/// @title FeeLib
/// @notice Protocol fee calculations with basis-point precision.
library FeeLib {
    /// @notice Calculates a fee amount from a gross asset amount.
    function calculateFee(uint256 amount, uint256 feeBps) internal pure returns (uint256) {
        return MathLib.mulDiv(amount, feeBps, Constants.BPS, MathLib.Rounding.Down);
    }

    /// @notice Converts asset-denominated fees to shares using upward rounding.
    function assetsToFeeShares(uint256 assets, uint256 supply, uint256 totalAssets_) internal pure returns (uint256) {
        if (assets == 0 || supply == 0 || totalAssets_ == 0) return 0;
        return MathLib.mulDiv(assets, supply, totalAssets_ - assets, MathLib.Rounding.Up);
    }
}
