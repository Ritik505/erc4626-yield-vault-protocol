// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Constants} from "../libraries/Constants.sol";
import {Errors} from "../libraries/Errors.sol";
import {MathLib} from "../libraries/MathLib.sol";
import {VaultStorage} from "./VaultStorage.sol";

/// @title SharePriceOracle
/// @notice Computes and validates vault share price from internal ERC4626 accounting.
abstract contract SharePriceOracle is VaultStorage {
    bytes32 internal constant SHARE_PRICE_ORACLE_SLOT = keccak256("defi.protocol.storage.share.price.oracle");

    struct SharePriceData {
        uint256 lastPrice;
        uint256 minPrice;
        uint256 maxPrice;
        uint64 lastUpdated;
        uint64 maxStaleness;
        uint16 maxDeviationBps;
        bool initialized;
        uint256[44] __gap;
    }

    event SharePriceOracleInitialized(uint64 maxStaleness, uint16 maxDeviationBps, uint256 minPrice, uint256 maxPrice);
    event SharePriceUpdated(uint256 price, uint256 previousPrice, uint64 updatedAt);
    event SharePriceBoundsUpdated(uint256 minPrice, uint256 maxPrice);
    event SharePriceValidationUpdated(uint64 maxStaleness, uint16 maxDeviationBps);

    /// @notice Returns the storage namespace used by the share price oracle.
    function _sharePriceOracleSlot() internal pure returns (bytes32) {
        return SHARE_PRICE_ORACLE_SLOT;
    }

    /// @notice Returns the share price oracle storage layout.
    function _sharePriceOracleStorage() internal pure returns (SharePriceData storage data) {
        bytes32 slot = SHARE_PRICE_ORACLE_SLOT;
        assembly {
            data.slot := slot
        }
    }

    /// @notice Initializes oracle validation parameters.
    function _initializeSharePriceOracle(
        uint64 maxStaleness_,
        uint16 maxDeviationBps_,
        uint256 minPrice_,
        uint256 maxPrice_
    ) internal {
        SharePriceData storage data = _sharePriceOracleStorage();
        if (data.initialized) revert Errors.AlreadyInitialized();
        _validateOracleConfig(maxStaleness_, maxDeviationBps_, minPrice_, maxPrice_);

        data.maxStaleness = maxStaleness_;
        data.maxDeviationBps = maxDeviationBps_;
        data.minPrice = minPrice_;
        data.maxPrice = maxPrice_;
        data.initialized = true;
        emit SharePriceOracleInitialized(maxStaleness_, maxDeviationBps_, minPrice_, maxPrice_);
    }

    /// @notice Returns the current raw share price from managed assets and total supply.
    function _currentSharePrice(uint256 totalSupply_) internal view returns (uint256) {
        if (totalSupply_ == 0) return Constants.WAD;
        return MathLib.mulDiv(_storedManagedAssets(), Constants.WAD, totalSupply_, MathLib.Rounding.Down);
    }

    /// @notice Returns the latest validated share price.
    function _latestSharePrice() internal view returns (uint256 price, uint64 updatedAt) {
        SharePriceData storage data = _sharePriceOracleStorage();
        if (!data.initialized) revert Errors.NotInitialized();
        if (data.lastPrice == 0) revert Errors.InvalidPrice();
        if (block.timestamp > data.lastUpdated + data.maxStaleness) revert Errors.StalePrice();
        return (data.lastPrice, data.lastUpdated);
    }

    /// @notice Updates and stores the validated share price.
    function _updateSharePrice(uint256 totalSupply_) internal returns (uint256 price) {
        SharePriceData storage data = _sharePriceOracleStorage();
        if (!data.initialized) revert Errors.NotInitialized();
        price = _currentSharePrice(totalSupply_);
        _validatePriceBounds(price, data.minPrice, data.maxPrice);
        _validateDeviation(data.lastPrice, price, data.maxDeviationBps);

        uint256 previousPrice = data.lastPrice;
        data.lastPrice = price;
        data.lastUpdated = uint64(block.timestamp);
        emit SharePriceUpdated(price, previousPrice, uint64(block.timestamp));
    }

    /// @notice Updates share price bounds.
    function _setSharePriceBounds(uint256 minPrice_, uint256 maxPrice_) internal {
        SharePriceData storage data = _sharePriceOracleStorage();
        if (!data.initialized) revert Errors.NotInitialized();
        if (minPrice_ == 0 || maxPrice_ < minPrice_) revert Errors.InvalidConfiguration();
        data.minPrice = minPrice_;
        data.maxPrice = maxPrice_;
        emit SharePriceBoundsUpdated(minPrice_, maxPrice_);
    }

    /// @notice Updates oracle staleness and deviation guards.
    function _setSharePriceValidation(uint64 maxStaleness_, uint16 maxDeviationBps_) internal {
        SharePriceData storage data = _sharePriceOracleStorage();
        if (!data.initialized) revert Errors.NotInitialized();
        if (maxStaleness_ == 0 || maxDeviationBps_ > Constants.BPS) revert Errors.InvalidConfiguration();
        data.maxStaleness = maxStaleness_;
        data.maxDeviationBps = maxDeviationBps_;
        emit SharePriceValidationUpdated(maxStaleness_, maxDeviationBps_);
    }

    /// @notice Returns oracle configuration and last observation.
    function _sharePriceOracleState()
        internal
        view
        returns (uint256 lastPrice, uint64 lastUpdated, uint64 maxStaleness, uint16 maxDeviationBps)
    {
        SharePriceData storage data = _sharePriceOracleStorage();
        return (data.lastPrice, data.lastUpdated, data.maxStaleness, data.maxDeviationBps);
    }

    /// @notice Returns share price min and max bounds.
    function _sharePriceBounds() internal view returns (uint256 minPrice, uint256 maxPrice) {
        SharePriceData storage data = _sharePriceOracleStorage();
        return (data.minPrice, data.maxPrice);
    }

    function _validateOracleConfig(uint64 maxStaleness_, uint16 maxDeviationBps_, uint256 minPrice_, uint256 maxPrice_)
        private
        pure
    {
        if (maxStaleness_ == 0 || maxDeviationBps_ > Constants.BPS) revert Errors.InvalidConfiguration();
        if (minPrice_ == 0 || maxPrice_ < minPrice_) revert Errors.InvalidConfiguration();
    }

    function _validatePriceBounds(uint256 price, uint256 minPrice, uint256 maxPrice) private pure {
        if (price == 0) revert Errors.InvalidPrice();
        if (price < minPrice || price > maxPrice) revert Errors.PriceOutOfBounds();
    }

    function _validateDeviation(uint256 previousPrice, uint256 newPrice, uint16 maxDeviationBps) private pure {
        if (previousPrice == 0 || maxDeviationBps == 0) return;
        uint256 delta = previousPrice > newPrice ? previousPrice - newPrice : newPrice - previousPrice;
        uint256 deviationBps = MathLib.mulDiv(delta, Constants.BPS, previousPrice, MathLib.Rounding.Up);
        if (deviationBps > maxDeviationBps) revert Errors.DeviationExceeded();
    }
}
