// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";

import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";
import {Errors} from "../../src/libraries/Errors.sol";

/// @title AccessControlTest
/// @notice Verifies owner-only administrative functions and ownership transfer flow.
contract AccessControlTest is Test {
    MockERC20 internal asset;
    YieldVault internal vault;

    address internal owner = address(this);
    address internal treasury = address(0xA11CE);

    address internal userA = address(0xA1);
    address internal userB = address(0xB0B);

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);

        vault = new YieldVault(
            asset,
            "Protocol Yield Vault",
            "pyvMA",
            treasury,
            10_000 ether,
            0
        );
    }

    /*//////////////////////////////////////////////////////////////
                              CAPS
    //////////////////////////////////////////////////////////////*/

    function test_OnlyOwnerCanSetCaps() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.setCaps(100 ether, 50 ether);
    }

    function test_OwnerCanSetCaps() public {
        vault.setCaps(100 ether, 50 ether);

        assertEq(vault.depositCap(), 100 ether);
        assertEq(vault.withdrawalCap(), 50 ether);
    }

    /*//////////////////////////////////////////////////////////////
                              FEES
    //////////////////////////////////////////////////////////////*/

    function test_OnlyOwnerCanSetFees() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.setFees(500, 100);
    }

    function test_OwnerCanSetFees() public {
        vault.setFees(500, 100);

        assertEq(vault.performanceFeeBps(), 500);
        assertEq(vault.managementFeeBps(), 100);
    }

    /*//////////////////////////////////////////////////////////////
                            TREASURY
    //////////////////////////////////////////////////////////////*/

    function test_OnlyOwnerCanSetTreasury() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.setTreasury(userA);
    }

    function test_OwnerCanSetTreasury() public {
        vault.setTreasury(userA);

        assertEq(vault.treasury(), userA);
    }

    /*//////////////////////////////////////////////////////////////
                            WHITELIST
    //////////////////////////////////////////////////////////////*/

    function test_OnlyOwnerCanEnableWhitelist() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.setWhitelistEnabled(true);
    }

    function test_OwnerCanEnableWhitelist() public {
        vault.setWhitelistEnabled(true);

        assertTrue(vault.whitelistEnabled());
    }

    function test_OnlyOwnerCanUpdateWhitelist() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.setWhitelistStatus(userB, true);
    }

    function test_OwnerCanUpdateWhitelist() public {
        vault.setWhitelistStatus(userB, true);

        assertTrue(vault.whitelist(userB));
    }

    /*//////////////////////////////////////////////////////////////
                                PAUSE
    //////////////////////////////////////////////////////////////*/

    function test_OnlyOwnerCanPause() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.pause();
    }

    function test_OnlyOwnerCanUnpause() public {
        vault.pause();

        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.unpause();
    }

    function test_OwnerCanPauseAndUnpause() public {
        vault.pause();

        assertTrue(vault.paused());

        vault.unpause();

        assertFalse(vault.paused());
    }

    /*//////////////////////////////////////////////////////////////
                         OWNERSHIP TRANSFER
    //////////////////////////////////////////////////////////////*/

    function test_OnlyOwnerCanTransferOwnership() public {
        vm.prank(userA);

        vm.expectRevert(Errors.Unauthorized.selector);
        vault.transferOwnership(userA);
    }

    function test_PendingOwnerMustAcceptOwnership() public {
        vault.transferOwnership(userA);

        vm.prank(userB);

        vm.expectRevert(Errors.PendingOwnerMissing.selector);
        vault.acceptOwnership();
    }

    function test_OwnershipTransferCompletesSuccessfully() public {
        vault.transferOwnership(userA);

        vm.prank(userA);
        vault.acceptOwnership();

        assertEq(vault.owner(), userA);
        assertEq(vault.pendingOwner(), address(0));
    }
}