// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {YieldVault} from "../../../src/vault/YieldVault.sol";
import {VaultFactory} from "../../../src/vault/VaultFactory.sol";
import {MockERC20} from "../../../src/mocks/MockERC20.sol";
import {Errors} from "../../../src/libraries/Errors.sol";

contract VaultFactoryTest is Test {
    VaultFactory internal factory;
    MockERC20 internal asset;

    address internal factoryOwner = address(this);
    address internal vaultOwner = address(0xA11CE);
    address internal treasury = address(0x7EA5);
    address internal stranger = address(0xBAD);

    function setUp() public {
        factory = new VaultFactory(factoryOwner);
        asset = new MockERC20("Mock Asset", "MA", 18);
    }

    function test_CreateVaultDeploysAndIndexesVault() public {
        VaultFactory.VaultConfig memory config = _config(bytes32("MA-1"));

        address predicted = factory.predictVaultAddress(config);
        address vault = factory.createVault(config);

        assertEq(vault, predicted);
        assertEq(factory.vaultForAsset(address(asset)), vault);
        assertTrue(factory.isVault(vault));
        assertEq(factory.vaultCount(), 1);

        address[] memory vaults = factory.allVaults();
        assertEq(vaults.length, 1);
        assertEq(vaults[0], vault);
    }

    function test_CreateVaultConfiguresYieldVault() public {
        VaultFactory.VaultConfig memory config = _config(bytes32("MA-2"));

        YieldVault vault = YieldVault(factory.createVault(config));

        assertEq(vault.asset(), address(asset));
        assertEq(vault.name(), "Protocol Yield Vault");
        assertEq(vault.symbol(), "pyvMA");
        assertEq(vault.treasury(), treasury);
        assertEq(vault.depositCap(), 10_000 ether);
        assertEq(vault.withdrawalCap(), 500 ether);
        assertEq(vault.owner(), address(factory));
        assertEq(vault.pendingOwner(), vaultOwner);
    }

    function test_VaultOwnerCanAcceptOwnership() public {
        YieldVault vault = YieldVault(factory.createVault(_config(bytes32("MA-3"))));

        vm.prank(vaultOwner);
        vault.acceptOwnership();

        assertEq(vault.owner(), vaultOwner);
        assertEq(vault.pendingOwner(), address(0));
    }

    function test_DuplicateAssetReverts() public {
        factory.createVault(_config(bytes32("MA-4")));

        vm.expectRevert(Errors.DuplicateVault.selector);
        factory.createVault(_config(bytes32("MA-5")));
    }

    function test_OnlyOwnerCanCreateVault() public {
        VaultFactory.VaultConfig memory config = _config(bytes32("MA-6"));

        vm.prank(stranger);
        vm.expectRevert(Errors.Unauthorized.selector);
        factory.createVault(config);
    }

    function test_PauseBlocksVaultCreation() public {
        factory.pause();

        vm.expectRevert(Errors.Paused.selector);
        factory.createVault(_config(bytes32("MA-7")));

        factory.unpause();
        address vault = factory.createVault(_config(bytes32("MA-7")));
        assertTrue(factory.isVault(vault));
    }

    function test_ZeroAddressesRevert() public {
        VaultFactory.VaultConfig memory config = _config(bytes32("MA-8"));
        config.treasury = address(0);

        vm.expectRevert(Errors.ZeroAddress.selector);
        factory.createVault(config);

        config = _config(bytes32("MA-9"));
        config.owner = address(0);

        vm.expectRevert(Errors.ZeroAddress.selector);
        factory.createVault(config);
    }

    function test_FactoryOwnershipIsTwoStep() public {
        factory.transferOwnership(vaultOwner);

        vm.prank(stranger);
        vm.expectRevert(Errors.PendingOwnerMissing.selector);
        factory.acceptOwnership();

        vm.prank(vaultOwner);
        factory.acceptOwnership();

        assertEq(factory.owner(), vaultOwner);
        assertEq(factory.pendingOwner(), address(0));
    }

    function test_OnlyOwnerCanPauseAndTransferOwnership() public {
        vm.prank(stranger);
        vm.expectRevert(Errors.Unauthorized.selector);
        factory.pause();

        vm.prank(stranger);
        vm.expectRevert(Errors.Unauthorized.selector);
        factory.transferOwnership(stranger);
    }

    function _config(bytes32 salt) internal view returns (VaultFactory.VaultConfig memory config) {
        config = VaultFactory.VaultConfig({
            asset: asset,
            name: "Protocol Yield Vault",
            symbol: "pyvMA",
            treasury: treasury,
            owner: vaultOwner,
            depositCap: 10_000 ether,
            withdrawalCap: 500 ether,
            salt: salt
        });
    }
}
