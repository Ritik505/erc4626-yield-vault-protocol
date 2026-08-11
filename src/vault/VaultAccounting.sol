// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Constants} from "../libraries/Constants.sol";
import {Errors} from "../libraries/Errors.sol";
import {MathLib} from "../libraries/MathLib.sol";
import {ValidationLib} from "../libraries/ValidationLib.sol";
import {VaultStorage} from "./VaultStorage.sol";

/// @title VaultAccounting
/// @notice Shared ERC4626 accounting, caps, and managed-asset mutation logic for vault modules.
abstract contract VaultAccounting is VaultStorage {
    using ValidationLib for uint256;

    event DepositAccountingApplied(address indexed receiver, uint256 assets, uint256 shares, uint256 managedAssets);
    event WithdrawAccountingApplied(address indexed owner, uint256 assets, uint256 shares, uint256 managedAssets);
    event YieldAccountingApplied(uint256 gainAssets, uint256 managedAssets);
    event LossAccountingApplied(uint256 lossAssets, uint256 managedAssets);
    event DonationIgnored(uint256 tokenBalance, uint256 managedAssets);

    /// @notice Converts assets to shares using ERC4626 rounding down.
    function _convertToShares(uint256 assets, uint256 totalSupply_) internal view returns (uint256) {
        return _convertToShares(assets, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Converts shares to assets using ERC4626 rounding down.
    function _convertToAssets(uint256 shares, uint256 totalSupply_) internal view returns (uint256) {
        return _convertToAssets(shares, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Previews shares minted for an asset deposit.
    function _previewDeposit(uint256 assets, uint256 totalSupply_) internal view returns (uint256) {
        if (totalSupply_ == 0) {
            if (assets <= Constants.MINIMUM_LIQUIDITY) return 0;
            return assets - Constants.MINIMUM_LIQUIDITY;
        }
        return _convertToShares(assets, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Previews assets required to mint exact shares.
    function _previewMint(uint256 shares, uint256 totalSupply_) internal view returns (uint256) {
        if (totalSupply_ == 0) return shares + Constants.MINIMUM_LIQUIDITY;
        return _convertToAssets(shares, totalSupply_, MathLib.Rounding.Up);
    }

    /// @notice Previews shares burned for an asset withdrawal.
    function _previewWithdraw(uint256 assets, uint256 totalSupply_) internal view returns (uint256) {
        return _convertToShares(assets, totalSupply_, MathLib.Rounding.Up);
    }

    /// @notice Previews assets returned for exact share redemption.
    function _previewRedeem(uint256 shares, uint256 totalSupply_) internal view returns (uint256) {
        return _convertToAssets(shares, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Returns the maximum assets that can be deposited.
    function _maxDeposit(address receiver) internal view returns (uint256) {
        if (_storedPaused()) return 0;
        if (_storedWhitelistEnabled() && !_storedWhitelistStatus(receiver)) return 0;
        uint256 depositCap = _storedDepositCap();
        uint256 managedAssets = _storedManagedAssets();
        if (depositCap == 0) return type(uint256).max;
        return depositCap > managedAssets ? depositCap - managedAssets : 0;
    }

    /// @notice Returns the maximum shares that can be minted.
    function _maxMint(address receiver, uint256 totalSupply_) internal view returns (uint256) {
        uint256 maxAssets = _maxDeposit(receiver);
        if (maxAssets == type(uint256).max) return maxAssets;
        return _convertToShares(maxAssets, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Returns the maximum assets withdrawable from an owner balance.
    function _maxWithdraw(uint256 ownerShares, uint256 totalSupply_) internal view returns (uint256) {
        if (_storedPaused()) return 0;
        uint256 assets = _convertToAssets(ownerShares, totalSupply_, MathLib.Rounding.Down);
        uint256 withdrawalCap = _storedWithdrawalCap();
        if (withdrawalCap == 0 || assets < withdrawalCap) return assets;
        return withdrawalCap;
    }

    /// @notice Returns the maximum shares redeemable from an owner balance.
    function _maxRedeem(uint256 ownerShares, uint256 totalSupply_) internal view returns (uint256) {
        uint256 maxAssets = _maxWithdraw(ownerShares, totalSupply_);
        return _convertToShares(maxAssets, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Validates deposit constraints before asset transfer.
    function _validateDeposit(address receiver, uint256 assets) internal view {
        assets.validateAmount();
        if (_storedWhitelistEnabled() && !_storedWhitelistStatus(receiver)) revert Errors.NotWhitelisted();
        uint256 depositCap = _storedDepositCap();
        if (depositCap != 0 && _storedManagedAssets() + assets > depositCap) revert Errors.CapExceeded();
    }

    /// @notice Validates withdrawal constraints before share burn.
    function _validateWithdraw(uint256 assets) internal view {
        assets.validateAmount();
        uint256 withdrawalCap = _storedWithdrawalCap();
        if (withdrawalCap != 0 && assets > withdrawalCap) revert Errors.CapExceeded();
        if (assets > _storedManagedAssets()) revert Errors.InsufficientAssets();
    }

    /// @notice Applies managed-asset accounting for a deposit.
    function _applyDepositAccounting(address receiver, uint256 assets, uint256 shares) internal {
        if (shares == 0) revert Errors.InsufficientShares();
        uint256 newManagedAssets = _storedManagedAssets() + assets;
        _setStoredManagedAssets(newManagedAssets);
        emit DepositAccountingApplied(receiver, assets, shares, newManagedAssets);
    }

    /// @notice Applies managed-asset accounting for a withdrawal.
    function _applyWithdrawAccounting(address owner, uint256 assets, uint256 shares) internal {
        if (shares == 0) revert Errors.InsufficientShares();
        uint256 managedAssets = _storedManagedAssets();
        if (assets > managedAssets) revert Errors.InsufficientAssets();
        uint256 newManagedAssets = managedAssets - assets;
        _setStoredManagedAssets(newManagedAssets);
        emit WithdrawAccountingApplied(owner, assets, shares, newManagedAssets);
    }

    /// @notice Accounts for realized strategy gain.
    function _applyYieldAccounting(uint256 gainAssets) internal {
        gainAssets.validateAmount();
        uint256 newManagedAssets = _storedManagedAssets() + gainAssets;
        _setStoredManagedAssets(newManagedAssets);
        emit YieldAccountingApplied(gainAssets, newManagedAssets);
    }

    /// @notice Accounts for realized strategy loss.
    function _applyLossAccounting(uint256 lossAssets) internal {
        lossAssets.validateAmount();
        uint256 managedAssets = _storedManagedAssets();
        if (lossAssets > managedAssets) revert Errors.InsufficientAssets();
        uint256 newManagedAssets = managedAssets - lossAssets;
        _setStoredManagedAssets(newManagedAssets);
        emit LossAccountingApplied(lossAssets, newManagedAssets);
    }

    /// @notice Emits an accounting event for unsolicited asset donations.
    function _ignoreDonation(uint256 tokenBalance) internal {
        uint256 managedAssets = _storedManagedAssets();
        if (tokenBalance <= managedAssets) revert Errors.InsufficientLiquidity();
        emit DonationIgnored(tokenBalance, managedAssets);
    }

    function _convertToShares(uint256 assets, uint256 totalSupply_, MathLib.Rounding rounding)
        internal
        view
        returns (uint256)
    {
        if (totalSupply_ == 0) return assets;
        uint256 managedAssets = _storedManagedAssets();
        if (managedAssets == 0) revert Errors.InsufficientLiquidity();
        return MathLib.mulDiv(assets, totalSupply_, managedAssets, rounding);
    }

    function _convertToAssets(uint256 shares, uint256 totalSupply_, MathLib.Rounding rounding)
        internal
        view
        returns (uint256)
    {
        if (totalSupply_ == 0) return shares;
        return MathLib.mulDiv(shares, _storedManagedAssets(), totalSupply_, rounding);
    }
}
