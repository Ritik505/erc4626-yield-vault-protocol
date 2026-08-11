// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../../src/vault/YieldVault.sol";
import {MockERC20} from "../../../src/mocks/MockERC20.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {Errors} from "../../../src/libraries/Errors.sol";

contract YieldVaultTest is Test {
    MockERC20 internal asset;
    YieldVault internal vault;

    address internal owner = address(this);
    address internal treasury = address(0xA11CE);
    address internal userA = address(0xA1);
    address internal userB = address(0xB0B);
    address internal operator = address(0x0A);

    uint256 internal constant INITIAL_BALANCE = 1_000_000 ether;

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);
        vault = new YieldVault(asset, "Protocol Yield Vault", "pyvMA", treasury, 10_000 ether, 0);

        asset.mint(userA, INITIAL_BALANCE);
        asset.mint(userB, INITIAL_BALANCE);

        vm.prank(userA);
        asset.approve(address(vault), type(uint256).max);
        vm.prank(userB);
        asset.approve(address(vault), type(uint256).max);
    }

    function test_DepositMintsSharesAndLocksMinimumLiquidity() public {
        uint256 assets = 100 ether;

        vm.prank(userA);
        uint256 shares = vault.deposit(assets, userA);

        assertEq(shares, assets - Constants.MINIMUM_LIQUIDITY);
        assertEq(vault.totalAssets(), assets);
        assertEq(vault.totalSupply(), assets);
        assertEq(vault.balanceOf(userA), assets - Constants.MINIMUM_LIQUIDITY);
        assertEq(vault.balanceOf(address(1)), Constants.MINIMUM_LIQUIDITY);
    }

    function test_MintPullsRequiredAssets() public {
        uint256 shares = 25 ether;
        uint256 expectedAssets = shares + Constants.MINIMUM_LIQUIDITY;

        vm.prank(userA);
        uint256 assets = vault.mint(shares, userA);

        assertEq(assets, expectedAssets);
        assertEq(vault.balanceOf(userA), shares);
        assertEq(vault.totalAssets(), expectedAssets);
    }

    function test_WithdrawBurnsRoundedUpShares() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);

        vm.prank(userA);
        uint256 shares = vault.withdraw(10 ether, userA, userA);

        assertEq(shares, 10 ether);
        assertEq(asset.balanceOf(userA), INITIAL_BALANCE - 90 ether);
        assertEq(vault.totalAssets(), 90 ether);
    }

    function test_RedeemReturnsAssets() public {
        vm.prank(userA);
        uint256 shares = vault.deposit(100 ether, userA);

        vm.prank(userA);
        uint256 assets = vault.redeem(shares, userA, userA);

        assertEq(assets, shares);
        assertEq(vault.balanceOf(userA), 0);
        assertEq(vault.totalAssets(), Constants.MINIMUM_LIQUIDITY);
    }

    function test_AllowanceAllowsDelegatedWithdraw() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);

        vm.prank(userA);
        vault.approve(operator, 10 ether);

        vm.prank(operator);
        uint256 shares = vault.withdraw(10 ether, userB, userA);

        assertEq(shares, 10 ether);
        assertEq(asset.balanceOf(userB), INITIAL_BALANCE + 10 ether);
        assertEq(vault.allowance(userA, operator), 0);
    }

    function test_DepositCapIsEnforced() public {
        vault.setCaps(50 ether, 0);

        vm.prank(userA);
        vm.expectRevert(Errors.CapExceeded.selector);
        vault.deposit(51 ether, userA);
    }

    function test_WithdrawalCapIsEnforced() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);
        vault.setCaps(1_000 ether, 5 ether);

        vm.prank(userA);
        vm.expectRevert(Errors.CapExceeded.selector);
        vault.withdraw(6 ether, userA, userA);
    }

    function test_WhitelistBlocksUnknownReceivers() public {
        vault.setWhitelistEnabled(true);
        vault.setWhitelistStatus(userA, true);

        vm.prank(userB);
        vm.expectRevert(Errors.NotWhitelisted.selector);
        vault.deposit(1 ether, userB);

        vm.prank(userA);
        vault.deposit(1 ether, userA);
    }

    function test_PauseBlocksUserActions() public {
        vault.pause();

        vm.prank(userA);
        vm.expectRevert(Errors.Paused.selector);
        vault.deposit(1 ether, userA);

        vault.unpause();
        vm.prank(userA);
        vault.deposit(1 ether, userA);
    }

    function test_FirstDepositorCannotMintZeroUsefulShares() public {
        vm.prank(userA);
        vm.expectRevert(Errors.InsufficientShares.selector);
        vault.deposit(Constants.MINIMUM_LIQUIDITY, userA);
    }

    function test_DonationDoesNotMoveAccountingOrSharePrice() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);

        vm.prank(userB);
        asset.transfer(address(vault), 100 ether);

        assertEq(vault.totalAssets(), 100 ether);
        assertEq(vault.convertToShares(1 ether), 1 ether);

        vm.prank(userB);
        uint256 userBShares = vault.deposit(1 ether, userB);

        assertEq(userBShares, 1 ether);
        assertEq(vault.totalAssets(), 101 ether);
    }

    function test_ReportYieldAccruesPerformanceFeeShares() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);
        vault.setFees(1_000, 0);
        asset.mint(address(vault), 10 ether);

        vault.reportYield(10 ether);

        assertEq(vault.totalAssets(), 110 ether);
        assertGt(vault.balanceOf(treasury), 0);
        assertGt(vault.highWaterMark(), Constants.WAD);
    }

    function test_ManagementFeeAccruesOnNextAction() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);
        vault.setFees(0, 100);

        vm.warp(block.timestamp + 365 days);

        vm.prank(userB);
        vault.deposit(10 ether, userB);

        assertGt(vault.balanceOf(treasury), 0);
    }

    function test_OnlyOwnerCanChangeCaps() public {
        vm.prank(userA);
        vm.expectRevert(Errors.Unauthorized.selector);
        vault.setCaps(1, 1);
    }

    function test_TwoStepOwnershipTransfer() public {
        vault.transferOwnership(userA);

        vm.prank(userB);
        vm.expectRevert(Errors.PendingOwnerMissing.selector);
        vault.acceptOwnership();

        vm.prank(userA);
        vault.acceptOwnership();

        assertEq(vault.owner(), userA);
    }

    function test_EmergencyWithdrawRequiresPause() public {
        vm.prank(userA);
        vault.deposit(100 ether, userA);

        vm.expectRevert(Errors.Paused.selector);
        vault.emergencyWithdraw(treasury, 1 ether);

        vault.pause();
        vault.emergencyWithdraw(treasury, 1 ether);

        assertEq(asset.balanceOf(treasury), 1 ether);
        assertEq(vault.totalAssets(), 99 ether);
    }
}
