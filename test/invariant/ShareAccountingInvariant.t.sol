// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";

import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Constants} from "../../src/libraries/Constants.sol";

contract ShareAccountingInvariant is StdInvariant, Test {
    YieldVault internal vault;
    MockERC20 internal asset;

    address internal constant TREASURY = address(0xAA);
    address internal constant USER_A = address(0xA1);
    address internal constant user_B = address(0xB2);

    uint256 internal constant INITIAL_BALANCE = 1_000_000 ether;

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);

        vault = new YieldVault(
            asset,
            "Protocol Yield Vault",
            "PYV",
            TREASURY,
            type(uint256).max,
            0
        );

        asset.mint(USER_A, INITIAL_BALANCE);
        asset.mint(user_B, INITIAL_BALANCE);

        vm.startPrank(USER_A);
        asset.approve(address(vault), type(uint256).max);
        vault.deposit(1_000 ether, USER_A);
        vm.stopPrank();

        vm.startPrank(user_B);
        asset.approve(address(vault), type(uint256).max);
        vault.deposit(500 ether, user_B);
        vm.stopPrank();

        targetContract(address(vault));
    }

    /// @notice Total supply should never fall below permanently locked liquidity.
    function invariant_TotalSupplyAlwaysExceedsLockedLiquidity() public view {
        assertGe(vault.totalSupply(), Constants.MINIMUM_LIQUIDITY);
    }

    /// @notice No tracked account should ever own more shares than total supply.
    function invariant_ShareBalancesNeverExceedSupply() public view {
        uint256 supply = vault.totalSupply();

        assertLe(vault.balanceOf(USER_A), supply);
        assertLe(vault.balanceOf(user_B), supply);
        assertLe(vault.balanceOf(TREASURY), supply);
        assertLe(vault.balanceOf(address(1)), supply);
    }

    /// @notice Internal accounting can never exceed the vault's actual token balance.
    function invariant_TotalAssetsNeverExceedTokenBalance() public view {
        assertLe(
            vault.totalAssets(),
            asset.balanceOf(address(vault))
        );
    }

    /// @notice Share/asset conversions should remain internally consistent.
    function invariant_ConvertFunctionsRemainConsistent() public view {
        if (vault.totalSupply() == 0) return;

        uint256 assets = 1 ether;

        uint256 shares = vault.convertToShares(assets);
        uint256 assetsBack = vault.convertToAssets(shares);

        // ERC4626 rounds down, so conversion back should never exceed original assets.
        assertLe(assetsBack, assets);
    }
}