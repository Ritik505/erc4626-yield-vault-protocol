// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Constants} from "../../src/libraries/Constants.sol";

/// @title WithdrawFuzzTest
/// @notice Fuzz tests covering ERC4626 withdrawals across arbitrary deposits.
contract WithdrawFuzzTest is Test {
    MockERC20 internal asset;
    YieldVault internal vault;

    address internal constant USER = address(0xA11CE);
    address internal constant TREASURY = address(0xBEEF);

    uint256 internal constant MAX_DEPOSIT = 1_000_000 ether;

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

        asset.mint(USER, MAX_DEPOSIT);

        vm.prank(USER);
        asset.approve(address(vault), type(uint256).max);
    }

    /// @notice Fuzzes withdrawals after arbitrary valid deposits.
    function testFuzz_Withdraw(
        uint256 depositAssets,
        uint256 withdrawAssets
    ) public {
        depositAssets = bound(
            depositAssets,
            Constants.MINIMUM_LIQUIDITY + 1,
            MAX_DEPOSIT
        );

        vm.startPrank(USER);

        vault.deposit(depositAssets, USER);

        withdrawAssets = bound(
            withdrawAssets,
            1,
            depositAssets - Constants.MINIMUM_LIQUIDITY
        );

        uint256 burnedShares =
            vault.withdraw(withdrawAssets, USER, USER);

        vm.stopPrank();

        assertEq(
            burnedShares,
            withdrawAssets
        );

        assertEq(
            vault.totalAssets(),
            depositAssets - withdrawAssets
        );

        assertEq(
            asset.balanceOf(address(vault)),
            depositAssets - withdrawAssets
        );

        assertEq(
            vault.balanceOf(USER),
            (depositAssets - Constants.MINIMUM_LIQUIDITY)
                - burnedShares
        );

        assertEq(
            vault.totalSupply(),
            vault.balanceOf(USER) + Constants.MINIMUM_LIQUIDITY
        );
    }
}