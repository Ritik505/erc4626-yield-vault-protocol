// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title Errors
/// @notice Custom errors shared by protocol contracts.
library Errors {
    error ZeroAddress();
    error ZeroAmount();
    error Unauthorized();
    error Paused();
    error ReentrantCall();
    error CapExceeded();
    error NotWhitelisted();
    error InsufficientShares();
    error InsufficientAssets();
    error InvalidFee();
    error InvalidReceiver();
    error PermitExpired();
    error InvalidSignature();
    error PendingOwnerMissing();
    error DuplicateVault();
    error VaultNotFound();
    error AlreadyInitialized();
    error NotInitialized();
    error InvalidConfiguration();
    error InvalidShareSupply();
    error InvalidPrice();
    error StalePrice();
    error DeviationExceeded();
    error PriceOutOfBounds();
    error InsufficientLiquidity();
}
