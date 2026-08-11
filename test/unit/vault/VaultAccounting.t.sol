// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {VaultAccounting} from "../../../src/vault/VaultAccounting.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {Errors} from "../../../src/libraries/Errors.sol";

contract VaultAccountingHarness is VaultAccounting {
    function initialize(address asset_, address treasury_, uint256 depositCap_, uint256 withdrawalCap_) external {
        _initializeVaultStorage(asset_, treasury_, depositCap_, withdrawalCap_);
    }

    function setManagedAssets(uint256 managedAssets_) external {
        _setStoredManagedAssets(managedAssets_);
    }

    function setPaused(bool paused_) external {
        _setStoredPaused(paused_);
    }

    function setWhitelistEnabled(bool enabled) external {
        _setStoredWhitelistEnabled(enabled);
    }

    function setWhitelistStatus(address account, bool allowed) external {
        _setStoredWhitelistStatus(account, allowed);
    }

    function setCaps(uint256 depositCap_, uint256 withdrawalCap_) external {
        _setStoredCaps(depositCap_, withdrawalCap_);
    }

    function managedAssets() external view returns (uint256) {
        return _storedManagedAssets();
    }

    function convertToShares(uint256 assets, uint256 totalSupply_) external view returns (uint256) {
        return _convertToShares(assets, totalSupply_);
    }

    function convertToAssets(uint256 shares, uint256 totalSupply_) external view returns (uint256) {
        return _convertToAssets(shares, totalSupply_);
    }

    function previewDeposit(uint256 assets, uint256 totalSupply_) external view returns (uint256) {
        return _previewDeposit(assets, totalSupply_);
    }

    function previewMint(uint256 shares, uint256 totalSupply_) external view returns (uint256) {
        return _previewMint(shares, totalSupply_);
    }

    function previewWithdraw(uint256 assets, uint256 totalSupply_) external view returns (uint256) {
        return _previewWithdraw(assets, totalSupply_);
    }

    function previewRedeem(uint256 shares, uint256 totalSupply_) external view returns (uint256) {
        return _previewRedeem(shares, totalSupply_);
    }

    function maxDeposit(address receiver) external view returns (uint256) {
        return _maxDeposit(receiver);
    }

    function maxMint(address receiver, uint256 totalSupply_) external view returns (uint256) {
        return _maxMint(receiver, totalSupply_);
    }

    function maxWithdraw(uint256 ownerShares, uint256 totalSupply_) external view returns (uint256) {
        return _maxWithdraw(ownerShares, totalSupply_);
    }

    function maxRedeem(uint256 ownerShares, uint256 totalSupply_) external view returns (uint256) {
        return _maxRedeem(ownerShares, totalSupply_);
    }

    function validateDeposit(address receiver, uint256 assets) external view {
        _validateDeposit(receiver, assets);
    }

    function validateWithdraw(uint256 assets) external view {
        _validateWithdraw(assets);
    }

    function applyDepositAccounting(address receiver, uint256 assets, uint256 shares) external {
        _applyDepositAccounting(receiver, assets, shares);
    }

    function applyWithdrawAccounting(address owner, uint256 assets, uint256 shares) external {
        _applyWithdrawAccounting(owner, assets, shares);
    }

    function applyYieldAccounting(uint256 gainAssets) external {
        _applyYieldAccounting(gainAssets);
    }

    function applyLossAccounting(uint256 lossAssets) external {
        _applyLossAccounting(lossAssets);
    }

    function ignoreDonation(uint256 tokenBalance) external {
        _ignoreDonation(tokenBalance);
    }
}

contract VaultAccountingTest is Test {
    VaultAccountingHarness internal accounting;

    address internal asset = address(0xA55E7);
    address internal treasury = address(0x7EA5);
    address internal userA = address(0xA11CE);
    address internal userB = address(0xB0B);

    function setUp() public {
        accounting = new VaultAccountingHarness();
        accounting.initialize(asset, treasury, 1_000 ether, 100 ether);
        accounting.setManagedAssets(100 ether);
    }

    function test_ConvertToSharesAndAssetsUseManagedAccounting() public view {
        assertEq(accounting.convertToShares(10 ether, 100 ether), 10 ether);
        assertEq(accounting.convertToAssets(10 ether, 100 ether), 10 ether);
    }

    function test_ConversionRoundsAsERC4626Requires() public {
        accounting.setManagedAssets(3);

        assertEq(accounting.convertToShares(1, 2), 0);
        assertEq(accounting.previewWithdraw(1, 2), 1);
        assertEq(accounting.previewMint(1, 2), 2);
    }

    function test_ConversionWithZeroSupplyIsOneToOne() public view {
        assertEq(accounting.convertToShares(11 ether, 0), 11 ether);
        assertEq(accounting.convertToAssets(11 ether, 0), 11 ether);
    }

    function test_ConversionRejectsZeroManagedAssetsWithExistingSupply() public {
        accounting.setManagedAssets(0);

        vm.expectRevert(Errors.InsufficientLiquidity.selector);
        accounting.convertToShares(1 ether, 100 ether);
    }

    function test_FirstDepositPreviewLocksMinimumLiquidity() public view {
        assertEq(accounting.previewDeposit(Constants.MINIMUM_LIQUIDITY, 0), 0);
        assertEq(accounting.previewDeposit(Constants.MINIMUM_LIQUIDITY + 1, 0), 1);
    }

    function test_PreviewMintAddsMinimumLiquidityOnFirstMint() public view {
        assertEq(accounting.previewMint(10 ether, 0), 10 ether + Constants.MINIMUM_LIQUIDITY);
    }

    function test_MaxDepositRespectsCapsPauseAndWhitelist() public {
        assertEq(accounting.maxDeposit(userA), 900 ether);

        accounting.setPaused(true);
        assertEq(accounting.maxDeposit(userA), 0);

        accounting.setPaused(false);
        accounting.setWhitelistEnabled(true);
        assertEq(accounting.maxDeposit(userA), 0);

        accounting.setWhitelistStatus(userA, true);
        assertEq(accounting.maxDeposit(userA), 900 ether);
    }

    function test_MaxDepositIsUnlimitedWhenCapIsZero() public {
        accounting.setCaps(0, 0);

        assertEq(accounting.maxDeposit(userA), type(uint256).max);
        assertEq(accounting.maxMint(userA, 100 ether), type(uint256).max);
    }

    function test_MaxWithdrawAndRedeemRespectWithdrawalCap() public view {
        assertEq(accounting.maxWithdraw(200 ether, 100 ether), 100 ether);
        assertEq(accounting.maxRedeem(200 ether, 100 ether), 100 ether);
    }

    function test_ValidateDepositRejectsZeroWhitelistAndCap() public {
        vm.expectRevert(Errors.ZeroAmount.selector);
        accounting.validateDeposit(userA, 0);

        accounting.setWhitelistEnabled(true);
        vm.expectRevert(Errors.NotWhitelisted.selector);
        accounting.validateDeposit(userB, 1 ether);

        accounting.setWhitelistStatus(userB, true);
        vm.expectRevert(Errors.CapExceeded.selector);
        accounting.validateDeposit(userB, 901 ether);
    }

    function test_ValidateWithdrawRejectsZeroCapAndInsufficientAssets() public {
        vm.expectRevert(Errors.ZeroAmount.selector);
        accounting.validateWithdraw(0);

        vm.expectRevert(Errors.CapExceeded.selector);
        accounting.validateWithdraw(101 ether);

        accounting.setCaps(1_000 ether, 0);
        vm.expectRevert(Errors.InsufficientAssets.selector);
        accounting.validateWithdraw(101 ether);
    }

    function test_ApplyDepositAccountingIncreasesManagedAssets() public {
        accounting.applyDepositAccounting(userA, 25 ether, 25 ether);

        assertEq(accounting.managedAssets(), 125 ether);
    }

    function test_ApplyDepositAccountingRejectsZeroShares() public {
        vm.expectRevert(Errors.InsufficientShares.selector);
        accounting.applyDepositAccounting(userA, 1 ether, 0);
    }

    function test_ApplyWithdrawAccountingDecreasesManagedAssets() public {
        accounting.applyWithdrawAccounting(userA, 25 ether, 25 ether);

        assertEq(accounting.managedAssets(), 75 ether);
    }

    function test_ApplyWithdrawAccountingRejectsZeroSharesAndInsufficientAssets() public {
        vm.expectRevert(Errors.InsufficientShares.selector);
        accounting.applyWithdrawAccounting(userA, 1 ether, 0);

        vm.expectRevert(Errors.InsufficientAssets.selector);
        accounting.applyWithdrawAccounting(userA, 101 ether, 1 ether);
    }

    function test_YieldAndLossAccountingMutateManagedAssets() public {
        accounting.applyYieldAccounting(10 ether);
        assertEq(accounting.managedAssets(), 110 ether);

        accounting.applyLossAccounting(15 ether);
        assertEq(accounting.managedAssets(), 95 ether);
    }

    function test_YieldAndLossAccountingRejectInvalidAmounts() public {
        vm.expectRevert(Errors.ZeroAmount.selector);
        accounting.applyYieldAccounting(0);

        vm.expectRevert(Errors.ZeroAmount.selector);
        accounting.applyLossAccounting(0);

        vm.expectRevert(Errors.InsufficientAssets.selector);
        accounting.applyLossAccounting(101 ether);
    }

    function test_IgnoreDonationOnlyAcceptsExcessTokenBalance() public {
        accounting.ignoreDonation(101 ether);

        vm.expectRevert(Errors.InsufficientLiquidity.selector);
        accounting.ignoreDonation(100 ether);
    }
}
