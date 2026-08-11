// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20Minimal} from "./IERC20Minimal.sol";

/// @title IYieldVault
/// @notice ERC4626-compatible protocol vault interface.
interface IYieldVault is IERC20Minimal {
    event Deposit(address indexed caller, address indexed owner, uint256 assets, uint256 shares);
    event Withdraw(
        address indexed caller, address indexed receiver, address indexed owner, uint256 assets, uint256 shares
    );
    event YieldReported(address indexed caller, uint256 gain, uint256 performanceFee);
    event ManagementFeeAccrued(uint256 assets, uint256 shares);
    event CapsUpdated(uint256 depositCap, uint256 withdrawalCap);
    event WhitelistStatusUpdated(address indexed account, bool allowed);
    event WhitelistEnabledUpdated(bool enabled);
    event TreasuryUpdated(address indexed treasury);
    event FeesUpdated(uint16 performanceFeeBps, uint16 managementFeeBps);
    event Paused(address indexed account);
    event Unpaused(address indexed account);

    function asset() external view returns (address);
    function totalAssets() external view returns (uint256);
    function convertToShares(uint256 assets) external view returns (uint256);
    function convertToAssets(uint256 shares) external view returns (uint256);
    function maxDeposit(address receiver) external view returns (uint256);
    function maxMint(address receiver) external view returns (uint256);
    function maxWithdraw(address owner) external view returns (uint256);
    function maxRedeem(address owner) external view returns (uint256);
    function previewDeposit(uint256 assets) external view returns (uint256);
    function previewMint(uint256 shares) external view returns (uint256);
    function previewWithdraw(uint256 assets) external view returns (uint256);
    function previewRedeem(uint256 shares) external view returns (uint256);
    function deposit(uint256 assets, address receiver) external returns (uint256 shares);
    function mint(uint256 shares, address receiver) external returns (uint256 assets);
    function withdraw(uint256 assets, address receiver, address owner) external returns (uint256 shares);
    function redeem(uint256 shares, address receiver, address owner) external returns (uint256 assets);
}
