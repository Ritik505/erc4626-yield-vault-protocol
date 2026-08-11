// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Constants} from "../libraries/Constants.sol";
import {Errors} from "../libraries/Errors.sol";
import {ValidationLib} from "../libraries/ValidationLib.sol";

/// @title VaultStorage
/// @notice Namespaced storage foundation for modular, upgrade-friendly vault components.
abstract contract VaultStorage {
    using ValidationLib for address;

    bytes32 internal constant VAULT_STORAGE_SLOT = keccak256("defi.protocol.storage.vault");

    struct Layout {
        address asset;
        address treasury;
        uint256 managedAssets;
        uint256 highWaterMark;
        uint256 depositCap;
        uint256 withdrawalCap;
        uint64 lastFeeAccrual;
        uint16 performanceFeeBps;
        uint16 managementFeeBps;
        uint16 protocolFeeBps;
        bool paused;
        bool whitelistEnabled;
        mapping(address account => bool allowed) whitelist;
        uint256[44] __gap;
    }

    event VaultStorageInitialized(address indexed asset, address indexed treasury);
    event StoredTreasuryUpdated(address indexed treasury);
    event StoredCapsUpdated(uint256 depositCap, uint256 withdrawalCap);
    event StoredFeesUpdated(uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps);
    event StoredPauseUpdated(bool paused);
    event StoredWhitelistEnabledUpdated(bool enabled);
    event StoredWhitelistStatusUpdated(address indexed account, bool allowed);
    event StoredManagedAssetsUpdated(uint256 managedAssets);
    event StoredHighWaterMarkUpdated(uint256 highWaterMark);

    /// @notice Returns the storage namespace used by vault modules.
    function _vaultStorageSlot() internal pure returns (bytes32) {
        return VAULT_STORAGE_SLOT;
    }

    /// @notice Returns the vault storage layout.
    function _vaultStorage() internal pure returns (Layout storage layout) {
        bytes32 slot = VAULT_STORAGE_SLOT;
        assembly {
            layout.slot := slot
        }
    }

    /// @notice Initializes storage values shared across vault modules.
    function _initializeVaultStorage(address asset_, address treasury_, uint256 depositCap_, uint256 withdrawalCap_)
        internal
    {
        Layout storage layout = _vaultStorage();
        if (layout.asset != address(0)) revert Errors.AlreadyInitialized();
        asset_.validateAddress();
        treasury_.validateAddress();

        layout.asset = asset_;
        layout.treasury = treasury_;
        layout.highWaterMark = Constants.WAD;
        layout.depositCap = depositCap_;
        layout.withdrawalCap = withdrawalCap_;
        layout.lastFeeAccrual = uint64(block.timestamp);

        emit VaultStorageInitialized(asset_, treasury_);
        emit StoredCapsUpdated(depositCap_, withdrawalCap_);
    }

    /// @notice Returns the stored vault asset.
    function _storedAsset() internal view returns (address) {
        return _vaultStorage().asset;
    }

    /// @notice Returns the stored treasury.
    function _storedTreasury() internal view returns (address) {
        return _vaultStorage().treasury;
    }

    /// @notice Returns internally accounted vault assets.
    function _storedManagedAssets() internal view returns (uint256) {
        return _vaultStorage().managedAssets;
    }

    /// @notice Returns the stored high-water mark.
    function _storedHighWaterMark() internal view returns (uint256) {
        return _vaultStorage().highWaterMark;
    }

    /// @notice Returns the stored deposit cap.
    function _storedDepositCap() internal view returns (uint256) {
        return _vaultStorage().depositCap;
    }

    /// @notice Returns the stored withdrawal cap.
    function _storedWithdrawalCap() internal view returns (uint256) {
        return _vaultStorage().withdrawalCap;
    }

    /// @notice Returns the stored last fee accrual timestamp.
    function _storedLastFeeAccrual() internal view returns (uint64) {
        return _vaultStorage().lastFeeAccrual;
    }

    /// @notice Returns all stored fee rates.
    function _storedFees()
        internal
        view
        returns (uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps)
    {
        Layout storage layout = _vaultStorage();
        return (layout.performanceFeeBps, layout.managementFeeBps, layout.protocolFeeBps);
    }

    /// @notice Returns whether vault actions are paused.
    function _storedPaused() internal view returns (bool) {
        return _vaultStorage().paused;
    }

    /// @notice Returns whether whitelist enforcement is enabled.
    function _storedWhitelistEnabled() internal view returns (bool) {
        return _vaultStorage().whitelistEnabled;
    }

    /// @notice Returns whether an account is whitelisted.
    function _storedWhitelistStatus(address account) internal view returns (bool) {
        return _vaultStorage().whitelist[account];
    }

    /// @notice Stores a new treasury address.
    function _setStoredTreasury(address treasury_) internal {
        treasury_.validateAddress();
        _vaultStorage().treasury = treasury_;
        emit StoredTreasuryUpdated(treasury_);
    }

    /// @notice Stores new deposit and withdrawal caps.
    function _setStoredCaps(uint256 depositCap_, uint256 withdrawalCap_) internal {
        Layout storage layout = _vaultStorage();
        layout.depositCap = depositCap_;
        layout.withdrawalCap = withdrawalCap_;
        emit StoredCapsUpdated(depositCap_, withdrawalCap_);
    }

    /// @notice Stores validated protocol fee rates.
    function _setStoredFees(uint16 performanceFeeBps_, uint16 managementFeeBps_, uint16 protocolFeeBps_) internal {
        if (performanceFeeBps_ > Constants.MAX_FEE_BPS) revert Errors.InvalidFee();
        if (managementFeeBps_ > Constants.MAX_FEE_BPS) revert Errors.InvalidFee();
        if (protocolFeeBps_ > Constants.MAX_FEE_BPS) revert Errors.InvalidFee();

        Layout storage layout = _vaultStorage();
        layout.performanceFeeBps = performanceFeeBps_;
        layout.managementFeeBps = managementFeeBps_;
        layout.protocolFeeBps = protocolFeeBps_;
        emit StoredFeesUpdated(performanceFeeBps_, managementFeeBps_, protocolFeeBps_);
    }

    /// @notice Stores a pause flag.
    function _setStoredPaused(bool paused_) internal {
        _vaultStorage().paused = paused_;
        emit StoredPauseUpdated(paused_);
    }

    /// @notice Stores the whitelist enforcement flag.
    function _setStoredWhitelistEnabled(bool enabled) internal {
        _vaultStorage().whitelistEnabled = enabled;
        emit StoredWhitelistEnabledUpdated(enabled);
    }

    /// @notice Stores an account whitelist status.
    function _setStoredWhitelistStatus(address account, bool allowed) internal {
        account.validateAddress();
        _vaultStorage().whitelist[account] = allowed;
        emit StoredWhitelistStatusUpdated(account, allowed);
    }

    /// @notice Stores managed assets after accounting changes.
    function _setStoredManagedAssets(uint256 managedAssets_) internal {
        _vaultStorage().managedAssets = managedAssets_;
        emit StoredManagedAssetsUpdated(managedAssets_);
    }

    /// @notice Stores high-water mark after share price changes.
    function _setStoredHighWaterMark(uint256 highWaterMark_) internal {
        if (highWaterMark_ == 0) revert Errors.InvalidConfiguration();
        _vaultStorage().highWaterMark = highWaterMark_;
        emit StoredHighWaterMarkUpdated(highWaterMark_);
    }

    /// @notice Stores the last fee accrual timestamp.
    function _setStoredLastFeeAccrual(uint64 lastFeeAccrual_) internal {
        _vaultStorage().lastFeeAccrual = lastFeeAccrual_;
    }
}
