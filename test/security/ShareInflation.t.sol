// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Constants} from "../../src/libraries/Constants.sol";
import {Errors} from "../../src/libraries/Errors.sol";

contract ShareInflationTest is Test {
    MockERC20 internal asset;
    YieldVault internal vault;
    address internal attacker = address(0xBAD);
    address internal treasury = address(0xCAFE);

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);
        vault = new YieldVault(asset, "Protocol Yield Vault", "pyvMA", treasury, type(uint256).max, 0);
        asset.mint(attacker, 1_000 ether);

        vm.prank(attacker);
        asset.approve(address(vault), type(uint256).max);
    }

    function test_FirstDepositMustExceedMinimumLiquidity() public {
        vm.prank(attacker);
        vm.expectRevert(Errors.InsufficientShares.selector);
        vault.deposit(Constants.MINIMUM_LIQUIDITY, attacker);
    }

    function test_MinimumLiquidityRemainsPermanentlyLocked() public {
        vm.prank(attacker);
        uint256 shares = vault.deposit(100 ether, attacker);

        vm.prank(attacker);
        vault.redeem(shares, attacker, attacker);

        assertEq(vault.totalSupply(), Constants.MINIMUM_LIQUIDITY);
        assertEq(vault.totalAssets(), Constants.MINIMUM_LIQUIDITY);
        assertEq(vault.balanceOf(address(1)), Constants.MINIMUM_LIQUIDITY);
    }
}
