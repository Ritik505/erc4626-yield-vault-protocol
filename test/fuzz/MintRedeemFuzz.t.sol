// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Constants} from "../../src/libraries/Constants.sol";

/// @title MintRedeemFuzzTest
/// @notice Fuzz tests covering ERC4626 mint and redeem flows across arbitrary inputs.
contract MintRedeemFuzzTest is Test {
    MockERC20 internal asset;
    YieldVault internal vault;

    address internal constant USER = address(0xA11CE);
    address internal constant TREASURY = address(0xBEEF);

    uint256 internal constant MAX_ASSETS = 1_000_000 ether;

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);

        vault = new YieldVault(
            asset,
            "Protocol Yield Vault",
            "pyvMA",
            TREASURY,
            type(uint256).max,
            0
        );

        asset.mint(USER, MAX_ASSETS);

        vm.prank(USER);
        asset.approve(address(vault), type(uint256).max);
    }

    /// @notice Fuzzes mint followed by redeem using arbitrary valid share amounts.
    function testFuzz_MintRedeem(uint256 sharesToMint) public {
        sharesToMint = bound(
            sharesToMint,
            1,
            MAX_ASSETS - Constants.MINIMUM_LIQUIDITY
        );

        vm.startPrank(USER);

        uint256 assetsSpent = vault.mint(sharesToMint, USER);

        uint256 assetsRedeemed = vault.redeem(
            sharesToMint,
            USER,
            USER
        );

        vm.stopPrank();

        assertEq(
            assetsSpent,
            sharesToMint + Constants.MINIMUM_LIQUIDITY
        );

        assertEq(
            assetsRedeemed,
            sharesToMint
        );

        assertEq(
            vault.balanceOf(USER),
            0
        );

        assertEq(
            vault.totalSupply(),
            Constants.MINIMUM_LIQUIDITY
        );

        assertEq(
            vault.totalAssets(),
            Constants.MINIMUM_LIQUIDITY
        );

        assertEq(
            asset.balanceOf(address(vault)),
            Constants.MINIMUM_LIQUIDITY
        );
    }
}