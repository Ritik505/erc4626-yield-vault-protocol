// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Errors} from "./Errors.sol";

/// @title ValidationLib
/// @notice Reusable validation helpers for public protocol entry points.
library ValidationLib {
    /// @notice Reverts when account is the zero address.
    function validateAddress(address account) internal pure {
        if (account == address(0)) revert Errors.ZeroAddress();
    }

    /// @notice Reverts when amount is zero.
    function validateAmount(uint256 amount) internal pure {
        if (amount == 0) revert Errors.ZeroAmount();
    }
}
