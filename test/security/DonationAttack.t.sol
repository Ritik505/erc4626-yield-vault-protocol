// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../src/vault/YieldVault.sol";
import {MockERC20} from "../../src/mocks/MockERC20.sol";

contract DonationAttackTest is Test {
    MockERC20 internal asset;
    YieldVault internal vault;
    address internal attacker = address(0xBAD);
    address internal victim = address(0xBEEF);
    address internal treasury = address(0xCAFE);

    function setUp() public {
        asset = new MockERC20("Mock Asset", "MA", 18);
        vault = new YieldVault(asset, "Protocol Yield Vault", "pyvMA", treasury, type(uint256).max, 0);

        asset.mint(attacker, 1_000 ether);
        asset.mint(victim, 1_000 ether);

        vm.prank(attacker);
        asset.approve(address(vault), type(uint256).max);
        vm.prank(victim);
        asset.approve(address(vault), type(uint256).max);
    }

    function test_DirectDonationCannotInflateSharePriceAgainstVictim() public {
        vm.prank(attacker);
        vault.deposit(100 ether, attacker);

        vm.prank(attacker);
        asset.transfer(address(vault), 900 ether);

        uint256 victimPreview = vault.previewDeposit(100 ether);

        vm.prank(victim);
        uint256 victimShares = vault.deposit(100 ether, victim);

        assertEq(victimShares, victimPreview);
        assertEq(victimShares, 100 ether);
        assertEq(vault.convertToAssets(victimShares), 100 ether);
    }
}
