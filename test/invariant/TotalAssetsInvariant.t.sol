// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";

import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";

/// @title TotalAssetsInvariant
/// @notice Ensures ERC4626 accounting remains internally consistent.
contract TotalAssetsInvariant is StdInvariant, Test {
    YieldVault internal vault;
    MockERC20 internal asset;

    address internal userA = address(0xA1);
    address internal userB = address(0xB1);

    uint256 internal constant INITIAL_BALANCE = 1_000_000 ether;

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);

        vault = new YieldVault(
            asset,
            "Protocol Yield Vault",
            "pyvMA",
            address(this),
            0,
            0
        );

        asset.mint(userA, INITIAL_BALANCE);
        asset.mint(userB, INITIAL_BALANCE);

        vm.prank(userA);
        asset.approve(address(vault), type(uint256).max);

        vm.prank(userB);
        asset.approve(address(vault), type(uint256).max);

        targetContract(address(vault));
    }

    // -----------------------------------------------------------------------
    // Asset Accounting
    // -----------------------------------------------------------------------

    /// @notice Managed assets should never exceed the actual ERC20 balance.
    function invariant_TotalAssetsNeverExceedTokenBalance() public view {
        assertLe(vault.totalAssets(), asset.balanceOf(address(vault)));
    }

    /// @notice totalAssets() is always non-negative.
    function invariant_TotalAssetsRemainNonNegative() public view {
        assertGe(vault.totalAssets(), 0);
    }

    /// @notice When shares exist, assets must exist.
    function invariant_NonZeroSupplyImpliesAssets() public view {
        if (vault.totalSupply() > 0) {
            assertGt(vault.totalAssets(), 0);
        }
    }

    /// @notice Share conversion should remain approximately reversible.
    function invariant_ShareAssetConversionsRemainConsistent() public view {
        uint256 assets = 100 ether;

        uint256 shares = vault.convertToShares(assets);
        uint256 assetsBack = vault.convertToAssets(shares);

        // Allow 1 wei rounding difference.
        assertApproxEqAbs(assets, assetsBack, 1);
    }
}