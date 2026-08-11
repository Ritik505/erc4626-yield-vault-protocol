// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Constants} from "../libraries/Constants.sol";
import {Errors} from "../libraries/Errors.sol";
import {FeeLib} from "../libraries/FeeLib.sol";
import {MathLib} from "../libraries/MathLib.sol";
import {VaultStorage} from "./VaultStorage.sol";

/// @title FeeManager
/// @notice Calculates and accrues vault management, performance, and protocol fees.
abstract contract FeeManager is VaultStorage {
    uint256 internal constant SECONDS_PER_YEAR = 365 days;

    event FeeConfigurationUpdated(uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps);
    event ManagementFeePreviewed(uint256 managedAssets, uint256 elapsed, uint256 feeAssets, uint256 feeShares);
    event ManagementFeeAccrued(uint256 feeAssets, uint256 feeShares, uint64 lastFeeAccrual);
    event PerformanceFeePreviewed(uint256 profitAssets, uint256 feeAssets, uint256 feeShares);
    event PerformanceFeeAccrued(uint256 profitAssets, uint256 feeAssets, uint256 feeShares, uint256 highWaterMark);

    /// @notice Returns the current fee configuration.
    function _feeConfiguration()
        internal
        view
        returns (uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps)
    {
        return _storedFees();
    }

    /// @notice Stores validated fee configuration.
    function _configureFees(uint16 performanceFeeBps_, uint16 managementFeeBps_, uint16 protocolFeeBps_) internal {
        _setStoredFees(performanceFeeBps_, managementFeeBps_, protocolFeeBps_);
        emit FeeConfigurationUpdated(performanceFeeBps_, managementFeeBps_, protocolFeeBps_);
    }

    /// @notice Previews annualized management fee assets and equivalent shares.
    function _previewManagementFee(uint256 totalSupply_) internal view returns (uint256 feeAssets, uint256 feeShares) {
        uint256 elapsed = block.timestamp - _storedLastFeeAccrual();
        feeAssets = _calculateManagementFeeAssets(_storedManagedAssets(), _managementFeeBps(), elapsed);
        feeShares = _feeShares(feeAssets, totalSupply_, _storedManagedAssets());
    }

    /// @notice Accrues management fees and updates the fee accrual timestamp.
    function _accrueManagementFee(uint256 totalSupply_) internal returns (uint256 feeAssets, uint256 feeShares) {
        uint256 elapsed = block.timestamp - _storedLastFeeAccrual();
        uint256 managedAssets_ = _storedManagedAssets();
        feeAssets = _calculateManagementFeeAssets(managedAssets_, _managementFeeBps(), elapsed);
        feeShares = _feeShares(feeAssets, totalSupply_, managedAssets_);
        _setStoredLastFeeAccrual(uint64(block.timestamp));
        emit ManagementFeeAccrued(feeAssets, feeShares, uint64(block.timestamp));
    }

    /// @notice Previews performance and protocol fees against the stored high-water mark.
    function _previewPerformanceFee(uint256 totalSupply_, uint256 newManagedAssets)
        internal
        view
        returns (uint256 profitAssets, uint256 feeAssets, uint256 feeShares)
    {
        profitAssets = _profitAboveHighWaterMark(totalSupply_, newManagedAssets);
        feeAssets = _calculatePerformanceFeeAssets(profitAssets);
        feeShares = _feeShares(feeAssets, totalSupply_, newManagedAssets);
    }

    /// @notice Accrues performance fees and raises the high-water mark when profitable.
    function _accruePerformanceFee(uint256 totalSupply_, uint256 newManagedAssets)
        internal
        returns (uint256 profitAssets, uint256 feeAssets, uint256 feeShares)
    {
        (profitAssets, feeAssets, feeShares) = _previewPerformanceFee(totalSupply_, newManagedAssets);
        _setStoredManagedAssets(newManagedAssets);
        _updateHighWaterMark(totalSupply_, newManagedAssets);
        emit PerformanceFeeAccrued(profitAssets, feeAssets, feeShares, _storedHighWaterMark());
    }

    /// @notice Calculates management fee assets for an elapsed period.
    function _calculateManagementFeeAssets(uint256 managedAssets_, uint16 managementFeeBps_, uint256 elapsed)
        internal
        pure
        returns (uint256)
    {
        if (managedAssets_ == 0 || managementFeeBps_ == 0 || elapsed == 0) return 0;
        return managedAssets_ * managementFeeBps_ * elapsed / Constants.BPS / SECONDS_PER_YEAR;
    }

    /// @notice Calculates performance plus protocol fee assets from profit.
    function _calculatePerformanceFeeAssets(uint256 profitAssets) internal view returns (uint256) {
        if (profitAssets == 0) return 0;
        (uint16 performanceFeeBps,, uint16 protocolFeeBps) = _storedFees();
        uint256 combinedFeeBps = uint256(performanceFeeBps) + protocolFeeBps;
        if (combinedFeeBps == 0) return 0;
        if (combinedFeeBps > Constants.BPS) revert Errors.InvalidFee();
        return FeeLib.calculateFee(profitAssets, combinedFeeBps);
    }

    /// @notice Converts fee assets into shares minted to the fee recipient.
    function _feeShares(uint256 feeAssets, uint256 totalSupply_, uint256 totalAssets_) internal pure returns (uint256) {
        if (feeAssets == 0) return 0;
        if (totalSupply_ == 0 || totalAssets_ == 0) revert Errors.InvalidShareSupply();
        if (feeAssets >= totalAssets_) revert Errors.InvalidFee();
        return FeeLib.assetsToFeeShares(feeAssets, totalSupply_, totalAssets_);
    }

    /// @notice Calculates profit above the high-water mark.
    function _profitAboveHighWaterMark(uint256 totalSupply_, uint256 newManagedAssets) internal view returns (uint256) {
        if (totalSupply_ == 0) return 0;
        uint256 previousHighWaterAssets =
            MathLib.mulDiv(totalSupply_, _storedHighWaterMark(), Constants.WAD, MathLib.Rounding.Up);
        if (newManagedAssets <= previousHighWaterAssets) return 0;
        return newManagedAssets - previousHighWaterAssets;
    }

    /// @notice Updates high-water mark from the latest managed assets and share supply.
    function _updateHighWaterMark(uint256 totalSupply_, uint256 managedAssets_) internal {
        if (totalSupply_ == 0) return;
        uint256 sharePrice = MathLib.mulDiv(managedAssets_, Constants.WAD, totalSupply_, MathLib.Rounding.Down);
        if (sharePrice > _storedHighWaterMark()) _setStoredHighWaterMark(sharePrice);
    }

    function _managementFeeBps() private view returns (uint16 managementFeeBps) {
        (, managementFeeBps,) = _storedFees();
    }
}
