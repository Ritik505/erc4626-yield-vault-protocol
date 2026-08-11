// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {SharePriceOracle} from "../../../src/vault/SharePriceOracle.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {Errors} from "../../../src/libraries/Errors.sol";

contract SharePriceOracleHarness is SharePriceOracle {
    function initializeVault(address asset_, address treasury_, uint256 managedAssets_) external {
        _initializeVaultStorage(asset_, treasury_, type(uint256).max, 0);
        _setStoredManagedAssets(managedAssets_);
    }

    function initializeOracle(uint64 maxStaleness_, uint16 maxDeviationBps_, uint256 minPrice_, uint256 maxPrice_)
        external
    {
        _initializeSharePriceOracle(maxStaleness_, maxDeviationBps_, minPrice_, maxPrice_);
    }

    function oracleSlot() external pure returns (bytes32) {
        return _sharePriceOracleSlot();
    }

    function currentSharePrice(uint256 totalSupply_) external view returns (uint256) {
        return _currentSharePrice(totalSupply_);
    }

    function latestSharePrice() external view returns (uint256 price, uint64 updatedAt) {
        return _latestSharePrice();
    }

    function updateSharePrice(uint256 totalSupply_) external returns (uint256) {
        return _updateSharePrice(totalSupply_);
    }

    function setManagedAssets(uint256 managedAssets_) external {
        _setStoredManagedAssets(managedAssets_);
    }

    function setSharePriceBounds(uint256 minPrice_, uint256 maxPrice_) external {
        _setSharePriceBounds(minPrice_, maxPrice_);
    }

    function setSharePriceValidation(uint64 maxStaleness_, uint16 maxDeviationBps_) external {
        _setSharePriceValidation(maxStaleness_, maxDeviationBps_);
    }

    function oracleState()
        external
        view
        returns (uint256 lastPrice, uint64 lastUpdated, uint64 maxStaleness, uint16 maxDeviationBps)
    {
        return _sharePriceOracleState();
    }

    function bounds() external view returns (uint256 minPrice, uint256 maxPrice) {
        return _sharePriceBounds();
    }
}

contract SharePriceOracleTest is Test {
    SharePriceOracleHarness internal oracle;

    address internal asset = address(0xA55E7);
    address internal treasury = address(0x7EA5);

    function setUp() public {
        oracle = new SharePriceOracleHarness();
        oracle.initializeVault(asset, treasury, 100 ether);
        oracle.initializeOracle(1 days, 500, 0.5 ether, 2 ether);
    }

    function test_CurrentSharePriceReturnsOneWadWhenSupplyIsZero() public view {
        assertEq(oracle.currentSharePrice(0), Constants.WAD);
    }

    function test_CurrentSharePriceUsesManagedAssetsAndSupply() public view {
        assertEq(oracle.currentSharePrice(100 ether), Constants.WAD);
        assertEq(oracle.currentSharePrice(50 ether), 2 ether);
    }

    function test_UpdateSharePriceStoresValidatedPrice() public {
        vm.warp(10);

        uint256 price = oracle.updateSharePrice(100 ether);
        (uint256 latestPrice, uint64 updatedAt) = oracle.latestSharePrice();

        assertEq(price, Constants.WAD);
        assertEq(latestPrice, Constants.WAD);
        assertEq(updatedAt, 10);
    }

    function test_LatestSharePriceRevertsBeforeFirstUpdate() public {
        vm.expectRevert(Errors.InvalidPrice.selector);
        oracle.latestSharePrice();
    }

    function test_LatestSharePriceRevertsWhenStale() public {
        vm.warp(10);
        oracle.updateSharePrice(100 ether);
        vm.warp(10 + 1 days + 1);

        vm.expectRevert(Errors.StalePrice.selector);
        oracle.latestSharePrice();
    }

    function test_UpdateSharePriceRejectsOutOfBoundsPrice() public {
        oracle.setManagedAssets(300 ether);

        vm.expectRevert(Errors.PriceOutOfBounds.selector);
        oracle.updateSharePrice(100 ether);

        oracle.setManagedAssets(10 ether);

        vm.expectRevert(Errors.PriceOutOfBounds.selector);
        oracle.updateSharePrice(100 ether);
    }

    function test_UpdateSharePriceRejectsExcessiveDeviation() public {
        oracle.updateSharePrice(100 ether);
        oracle.setManagedAssets(106 ether);

        vm.expectRevert(Errors.DeviationExceeded.selector);
        oracle.updateSharePrice(100 ether);
    }

    function test_UpdateSharePriceAllowsDeviationWithinLimit() public {
        oracle.updateSharePrice(100 ether);
        oracle.setManagedAssets(105 ether);

        uint256 price = oracle.updateSharePrice(100 ether);

        assertEq(price, 1.05 ether);
    }

    function test_ZeroDeviationLimitDisablesDeviationCheck() public {
        oracle.setSharePriceValidation(1 days, 0);
        oracle.updateSharePrice(100 ether);
        oracle.setManagedAssets(150 ether);

        uint256 price = oracle.updateSharePrice(100 ether);

        assertEq(price, 1.5 ether);
    }

    function test_SetSharePriceBoundsUpdatesBounds() public {
        oracle.setSharePriceBounds(0.8 ether, 1.2 ether);

        (uint256 minPrice, uint256 maxPrice) = oracle.bounds();
        assertEq(minPrice, 0.8 ether);
        assertEq(maxPrice, 1.2 ether);
    }

    function test_SetSharePriceBoundsRequiresInitializedOracle() public {
        SharePriceOracleHarness freshOracle = new SharePriceOracleHarness();

        vm.expectRevert(Errors.NotInitialized.selector);
        freshOracle.setSharePriceBounds(1, 2);
    }

    function test_SetSharePriceBoundsRejectsInvalidBounds() public {
        vm.expectRevert(Errors.InvalidConfiguration.selector);
        oracle.setSharePriceBounds(0, 1 ether);

        vm.expectRevert(Errors.InvalidConfiguration.selector);
        oracle.setSharePriceBounds(2 ether, 1 ether);
    }

    function test_SetSharePriceValidationUpdatesConfig() public {
        oracle.setSharePriceValidation(2 days, 1_000);
        (,, uint64 maxStaleness, uint16 maxDeviationBps) = oracle.oracleState();

        assertEq(maxStaleness, 2 days);
        assertEq(maxDeviationBps, 1_000);
    }

    function test_SetSharePriceValidationRejectsInvalidConfig() public {
        vm.expectRevert(Errors.InvalidConfiguration.selector);
        oracle.setSharePriceValidation(0, 100);

        vm.expectRevert(Errors.InvalidConfiguration.selector);
        oracle.setSharePriceValidation(1 days, uint16(Constants.BPS + 1));
    }

    function test_InitializeOracleRejectsInvalidConfig() public {
        SharePriceOracleHarness freshOracle = new SharePriceOracleHarness();

        vm.expectRevert(Errors.InvalidConfiguration.selector);
        freshOracle.initializeOracle(0, 0, 1, 2);

        vm.expectRevert(Errors.InvalidConfiguration.selector);
        freshOracle.initializeOracle(1 days, uint16(Constants.BPS + 1), 1, 2);

        vm.expectRevert(Errors.InvalidConfiguration.selector);
        freshOracle.initializeOracle(1 days, 0, 0, 2);
    }

    function test_InitializeOracleCanOnlyRunOnce() public {
        vm.expectRevert(Errors.AlreadyInitialized.selector);
        oracle.initializeOracle(1 days, 500, 0.5 ether, 2 ether);
    }

    function test_OracleSlotIsStable() public view {
        assertEq(oracle.oracleSlot(), keccak256("defi.protocol.storage.share.price.oracle"));
    }
}
