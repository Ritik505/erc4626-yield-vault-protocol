// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {FeeManager} from "../../../src/vault/FeeManager.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {Errors} from "../../../src/libraries/Errors.sol";

contract FeeManagerHarness is FeeManager {
    function initialize(address asset_, address treasury_, uint256 managedAssets_, uint256 highWaterMark_) external {
        _initializeVaultStorage(asset_, treasury_, type(uint256).max, 0);
        _setStoredManagedAssets(managedAssets_);
        _setStoredHighWaterMark(highWaterMark_);
    }

    function configureFees(uint16 performanceFeeBps_, uint16 managementFeeBps_, uint16 protocolFeeBps_) external {
        _configureFees(performanceFeeBps_, managementFeeBps_, protocolFeeBps_);
    }

    function fees() external view returns (uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps) {
        return _feeConfiguration();
    }

    function previewManagementFee(uint256 totalSupply_)
        external
        view
        returns (uint256 feeAssets, uint256 mintedShares)
    {
        return _previewManagementFee(totalSupply_);
    }

    function accrueManagementFee(uint256 totalSupply_) external returns (uint256 feeAssets, uint256 mintedShares) {
        return _accrueManagementFee(totalSupply_);
    }

    function previewPerformanceFee(uint256 totalSupply_, uint256 newManagedAssets)
        external
        view
        returns (uint256 profitAssets, uint256 feeAssets, uint256 mintedShares)
    {
        return _previewPerformanceFee(totalSupply_, newManagedAssets);
    }

    function accruePerformanceFee(uint256 totalSupply_, uint256 newManagedAssets)
        external
        returns (uint256 profitAssets, uint256 feeAssets, uint256 mintedShares)
    {
        return _accruePerformanceFee(totalSupply_, newManagedAssets);
    }

    function calculateManagementFeeAssets(uint256 managedAssets_, uint16 managementFeeBps_, uint256 elapsed)
        external
        pure
        returns (uint256)
    {
        return _calculateManagementFeeAssets(managedAssets_, managementFeeBps_, elapsed);
    }

    function calculatePerformanceFeeAssets(uint256 profitAssets) external view returns (uint256) {
        return _calculatePerformanceFeeAssets(profitAssets);
    }

    function feeShares(uint256 feeAssets, uint256 totalSupply_, uint256 totalAssets_) external pure returns (uint256) {
        return _feeShares(feeAssets, totalSupply_, totalAssets_);
    }

    function highWaterMark() external view returns (uint256) {
        return _storedHighWaterMark();
    }

    function managedAssets() external view returns (uint256) {
        return _storedManagedAssets();
    }

    function lastFeeAccrual() external view returns (uint64) {
        return _storedLastFeeAccrual();
    }
}

contract FeeManagerTest is Test {
    FeeManagerHarness internal manager;

    address internal asset = address(0xA55E7);
    address internal treasury = address(0x7EA5);

    function setUp() public {
        manager = new FeeManagerHarness();
        vm.warp(1_000);
        manager.initialize(asset, treasury, 100 ether, Constants.WAD);
    }

    function test_ConfigureFeesStoresValidatedRates() public {
        manager.configureFees(500, 100, 50);
        (uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps) = manager.fees();

        assertEq(performanceFeeBps, 500);
        assertEq(managementFeeBps, 100);
        assertEq(protocolFeeBps, 50);
    }

    function test_ConfigureFeesRejectsRatesAboveMaximum() public {
        vm.expectRevert(Errors.InvalidFee.selector);
        manager.configureFees(uint16(Constants.MAX_FEE_BPS + 1), 0, 0);

        vm.expectRevert(Errors.InvalidFee.selector);
        manager.configureFees(0, uint16(Constants.MAX_FEE_BPS + 1), 0);

        vm.expectRevert(Errors.InvalidFee.selector);
        manager.configureFees(0, 0, uint16(Constants.MAX_FEE_BPS + 1));
    }

    function test_ManagementFeePreviewIsZeroForNoElapsedTime() public {
        manager.configureFees(0, 100, 0);

        (uint256 feeAssets, uint256 feeShares) = manager.previewManagementFee(100 ether);

        assertEq(feeAssets, 0);
        assertEq(feeShares, 0);
    }

    function test_ManagementFeeAccruesAnnualizedAssetsAndShares() public {
        manager.configureFees(0, 100, 0);
        vm.warp(block.timestamp + 365 days);

        (uint256 feeAssets, uint256 feeShares) = manager.accrueManagementFee(100 ether);

        assertEq(feeAssets, 1 ether);
        assertEq(feeShares, 1010101010101010102);
        assertEq(manager.lastFeeAccrual(), block.timestamp);
    }

    function test_ManagementFeeCalculationHandlesZeroInputs() public view {
        assertEq(manager.calculateManagementFeeAssets(0, 100, 365 days), 0);
        assertEq(manager.calculateManagementFeeAssets(100 ether, 0, 365 days), 0);
        assertEq(manager.calculateManagementFeeAssets(100 ether, 100, 0), 0);
    }

    function test_PerformanceFeePreviewUsesHighWaterMarkProfitOnly() public {
        manager.configureFees(1_000, 0, 500);

        (uint256 profitAssets, uint256 feeAssets, uint256 feeShares) =
            manager.previewPerformanceFee(100 ether, 120 ether);

        assertEq(profitAssets, 20 ether);
        assertEq(feeAssets, 3 ether);
        assertEq(feeShares, 2564102564102564103);
    }

    function test_PerformanceFeePreviewIsZeroBelowHighWaterMark() public {
        manager.configureFees(1_000, 0, 500);

        (uint256 profitAssets, uint256 feeAssets, uint256 feeShares) =
            manager.previewPerformanceFee(100 ether, 99 ether);

        assertEq(profitAssets, 0);
        assertEq(feeAssets, 0);
        assertEq(feeShares, 0);
    }

    function test_PerformanceFeeAccrualStoresAssetsAndRaisesHighWaterMark() public {
        manager.configureFees(1_000, 0, 0);

        (uint256 profitAssets, uint256 feeAssets, uint256 feeShares) =
            manager.accruePerformanceFee(100 ether, 110 ether);

        assertEq(profitAssets, 10 ether);
        assertEq(feeAssets, 1 ether);
        assertEq(feeShares, 917431192660550459);
        assertEq(manager.managedAssets(), 110 ether);
        assertEq(manager.highWaterMark(), 1.1 ether);
    }

    function test_PerformanceFeeAssetsCombinesProtocolAndPerformanceFees() public {
        manager.configureFees(700, 0, 300);

        assertEq(manager.calculatePerformanceFeeAssets(10 ether), 1 ether);
    }

    function test_FeeSharesRejectsInvalidSupplyOrAssets() public {
        vm.expectRevert(Errors.InvalidShareSupply.selector);
        manager.feeShares(1 ether, 0, 100 ether);

        vm.expectRevert(Errors.InvalidShareSupply.selector);
        manager.feeShares(1 ether, 100 ether, 0);

        vm.expectRevert(Errors.InvalidFee.selector);
        manager.feeShares(100 ether, 100 ether, 100 ether);
    }

    function test_FeeSharesRoundsUp() public view {
        uint256 shares = manager.feeShares(1, 10, 3);

        assertEq(shares, 5);
    }
}
