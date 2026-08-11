// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title MathLib
/// @notice Small math helpers for deterministic vault rounding.
library MathLib {
    enum Rounding {
        Down,
        Up
    }

    /// @notice Multiplies x by y and divides by denominator with configurable rounding.
    function mulDiv(uint256 x, uint256 y, uint256 denominator, Rounding rounding)
        internal
        pure
        returns (uint256 result)
    {
        result = (x * y) / denominator;
        if (rounding == Rounding.Up && mulmod(x, y, denominator) != 0) {
            unchecked {
                ++result;
            }
        }
    }
}
