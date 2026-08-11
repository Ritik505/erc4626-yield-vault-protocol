// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Constants} from "../../src/libraries/Constants.sol";

/// @title DepositFuzzTest
/// @notice Fuzz tests covering ERC4626 deposit accounting across arbitrary inputs.
contract DepositFuzzTest is Test {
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

    /// @notice Fuzzes first deposits across arbitrary valid asset amounts.
    function testFuzz_Deposit(uint256 assets) public {
        assets = bound(
            assets,
            Constants.MINIMUM_LIQUIDITY + 1,
            MAX_DEPOSIT
        );

        vm.prank(USER);
        uint256 shares = vault.deposit(assets, USER);

        assertEq(
            shares,
            assets - Constants.MINIMUM_LIQUIDITY
        );

        assertEq(
            vault.totalAssets(),
            assets
        );

        assertEq(
            vault.balanceOf(USER),
            shares
        );

        assertEq(
            vault.totalSupply(),
            assets
        );

        assertEq(
            asset.balanceOf(address(vault)),
            assets
        );
    }
}