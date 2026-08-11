// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test} from "forge-std/Test.sol";
import {VaultStorage} from "../../../src/vault/VaultStorage.sol";
import {Constants} from "../../../src/libraries/Constants.sol";
import {Errors} from "../../../src/libraries/Errors.sol";

contract VaultStorageHarness is VaultStorage {
    function initialize(address asset_, address treasury_, uint256 depositCap_, uint256 withdrawalCap_) external {
        _initializeVaultStorage(asset_, treasury_, depositCap_, withdrawalCap_);
    }

    function storageSlot() external pure returns (bytes32) {
        return _vaultStorageSlot();
    }

    function asset() external view returns (address) {
        return _storedAsset();
    }

    function treasury() external view returns (address) {
        return _storedTreasury();
    }

    function managedAssets() external view returns (uint256) {
        return _storedManagedAssets();
    }

    function highWaterMark() external view returns (uint256) {
        return _storedHighWaterMark();
    }

    function depositCap() external view returns (uint256) {
        return _storedDepositCap();
    }

    function withdrawalCap() external view returns (uint256) {
        return _storedWithdrawalCap();
    }

    function lastFeeAccrual() external view returns (uint64) {
        return _storedLastFeeAccrual();
    }

    function fees() external view returns (uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps) {
        return _storedFees();
    }

    function paused() external view returns (bool) {
        return _storedPaused();
    }

    function whitelistEnabled() external view returns (bool) {
        return _storedWhitelistEnabled();
    }

    function whitelistStatus(address account) external view returns (bool) {
        return _storedWhitelistStatus(account);
    }

    function setTreasury(address treasury_) external {
        _setStoredTreasury(treasury_);
    }

    function setCaps(uint256 depositCap_, uint256 withdrawalCap_) external {
        _setStoredCaps(depositCap_, withdrawalCap_);
    }

    function setFees(uint16 performanceFeeBps_, uint16 managementFeeBps_, uint16 protocolFeeBps_) external {
        _setStoredFees(performanceFeeBps_, managementFeeBps_, protocolFeeBps_);
    }

    function setPaused(bool paused_) external {
        _setStoredPaused(paused_);
    }

    function setWhitelistEnabled(bool enabled) external {
        _setStoredWhitelistEnabled(enabled);
    }

    function setWhitelistStatus(address account, bool allowed) external {
        _setStoredWhitelistStatus(account, allowed);
    }

    function setManagedAssets(uint256 managedAssets_) external {
        _setStoredManagedAssets(managedAssets_);
    }

    function setHighWaterMark(uint256 highWaterMark_) external {
        _setStoredHighWaterMark(highWaterMark_);
    }

    function setLastFeeAccrual(uint64 lastFeeAccrual_) external {
        _setStoredLastFeeAccrual(lastFeeAccrual_);
    }
}

contract VaultStorageTest is Test {
    VaultStorageHarness internal harness;

    address internal asset = address(0xA55E7);
    address internal treasury = address(0x7EA5);
    address internal userA = address(0xA11CE);

    function setUp() public {
        harness = new VaultStorageHarness();
    }

    function test_InitializeStoresCoreVaultConfiguration() public {
        vm.warp(1234);

        harness.initialize(asset, treasury, 10_000 ether, 500 ether);

        assertEq(harness.asset(), asset);
        assertEq(harness.treasury(), treasury);
        assertEq(harness.depositCap(), 10_000 ether);
        assertEq(harness.withdrawalCap(), 500 ether);
        assertEq(harness.highWaterMark(), Constants.WAD);
        assertEq(harness.lastFeeAccrual(), 1234);
    }

    function test_InitializeRejectsZeroAddresses() public {
        vm.expectRevert(Errors.ZeroAddress.selector);
        harness.initialize(address(0), treasury, 0, 0);

        vm.expectRevert(Errors.ZeroAddress.selector);
        harness.initialize(asset, address(0), 0, 0);
    }

    function test_InitializeCanOnlyRunOnce() public {
        harness.initialize(asset, treasury, 0, 0);

        vm.expectRevert(Errors.AlreadyInitialized.selector);
        harness.initialize(asset, treasury, 0, 0);
    }

    function test_SetTreasuryUpdatesStoredTreasury() public {
        harness.initialize(asset, treasury, 0, 0);

        harness.setTreasury(userA);

        assertEq(harness.treasury(), userA);
    }

    function test_SetTreasuryRejectsZeroAddress() public {
        harness.initialize(asset, treasury, 0, 0);

        vm.expectRevert(Errors.ZeroAddress.selector);
        harness.setTreasury(address(0));
    }

    function test_SetCapsUpdatesDepositAndWithdrawalCaps() public {
        harness.initialize(asset, treasury, 0, 0);

        harness.setCaps(1_000 ether, 100 ether);

        assertEq(harness.depositCap(), 1_000 ether);
        assertEq(harness.withdrawalCap(), 100 ether);
    }

    function test_SetFeesStoresPackedFeeRates() public {
        harness.initialize(asset, treasury, 0, 0);

        harness.setFees(100, 200, 300);
        (uint16 performanceFeeBps, uint16 managementFeeBps, uint16 protocolFeeBps) = harness.fees();

        assertEq(performanceFeeBps, 100);
        assertEq(managementFeeBps, 200);
        assertEq(protocolFeeBps, 300);
    }

    function test_SetFeesRejectsRatesAboveMaximum() public {
        harness.initialize(asset, treasury, 0, 0);

        vm.expectRevert(Errors.InvalidFee.selector);
        harness.setFees(uint16(Constants.MAX_FEE_BPS + 1), 0, 0);

        vm.expectRevert(Errors.InvalidFee.selector);
        harness.setFees(0, uint16(Constants.MAX_FEE_BPS + 1), 0);

        vm.expectRevert(Errors.InvalidFee.selector);
        harness.setFees(0, 0, uint16(Constants.MAX_FEE_BPS + 1));
    }

    function test_PauseAndWhitelistFlagsAreStored() public {
        harness.initialize(asset, treasury, 0, 0);

        harness.setPaused(true);
        harness.setWhitelistEnabled(true);
        harness.setWhitelistStatus(userA, true);

        assertTrue(harness.paused());
        assertTrue(harness.whitelistEnabled());
        assertTrue(harness.whitelistStatus(userA));
    }

    function test_WhitelistStatusRejectsZeroAddress() public {
        harness.initialize(asset, treasury, 0, 0);

        vm.expectRevert(Errors.ZeroAddress.selector);
        harness.setWhitelistStatus(address(0), true);
    }

    function test_AccountingFieldsAreStored() public {
        harness.initialize(asset, treasury, 0, 0);

        harness.setManagedAssets(42 ether);
        harness.setHighWaterMark(1.2 ether);
        harness.setLastFeeAccrual(99);

        assertEq(harness.managedAssets(), 42 ether);
        assertEq(harness.highWaterMark(), 1.2 ether);
        assertEq(harness.lastFeeAccrual(), 99);
    }

    function test_HighWaterMarkCannotBeZero() public {
        harness.initialize(asset, treasury, 0, 0);

        vm.expectRevert(Errors.InvalidConfiguration.selector);
        harness.setHighWaterMark(0);
    }

    function test_StorageSlotIsStable() public view {
        bytes32 expected = keccak256("defi.protocol.storage.vault");

        assertEq(harness.storageSlot(), expected);
    }
}
