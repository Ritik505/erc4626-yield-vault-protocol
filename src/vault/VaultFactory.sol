// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20Minimal} from "../interfaces/IERC20Minimal.sol";
import {Errors} from "../libraries/Errors.sol";
import {ValidationLib} from "../libraries/ValidationLib.sol";
import {YieldVault} from "./YieldVault.sol";

/// @title VaultFactory
/// @notice Deploys and indexes canonical ERC4626 yield vaults for protocol assets.
contract VaultFactory {
    using ValidationLib for address;

    struct VaultConfig {
        IERC20Minimal asset;
        string name;
        string symbol;
        address treasury;
        address owner;
        uint256 depositCap;
        uint256 withdrawalCap;
        bytes32 salt;
    }

    address public owner;
    address public pendingOwner;
    bool public paused;

    address[] private _vaults;

    mapping(address asset => address vault) public vaultForAsset;
    mapping(address vault => bool deployedByFactory) public isVault;

    event VaultCreated(
        address indexed asset,
        address indexed vault,
        address indexed owner,
        address treasury,
        uint256 depositCap,
        uint256 withdrawalCap,
        bytes32 salt
    );
    event Paused(address indexed account);
    event Unpaused(address indexed account);
    event OwnershipTransferStarted(address indexed previousOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Errors.Unauthorized();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert Errors.Paused();
        _;
    }

    constructor(address owner_) {
        owner_.validateAddress();
        owner = owner_;
        emit OwnershipTransferred(address(0), owner_);
    }

    /// @notice Deploys a canonical vault for an asset and starts vault ownership transfer.
    function createVault(VaultConfig calldata config) external onlyOwner whenNotPaused returns (address vault) {
        _validateConfig(config);
        bytes32 deploymentSalt = _deriveSalt(config);
        vault = address(
            new YieldVault{salt: deploymentSalt}(
                config.asset, config.name, config.symbol, config.treasury, config.depositCap, config.withdrawalCap
            )
        );

        vaultForAsset[address(config.asset)] = vault;
        isVault[vault] = true;
        _vaults.push(vault);
        YieldVault(vault).transferOwnership(config.owner);

        emit VaultCreated(
            address(config.asset),
            vault,
            config.owner,
            config.treasury,
            config.depositCap,
            config.withdrawalCap,
            deploymentSalt
        );
    }

    /// @notice Computes the deterministic address for a vault config.
    function predictVaultAddress(VaultConfig calldata config) external view returns (address) {
        bytes32 deploymentSalt = _deriveSalt(config);
        bytes32 bytecodeHash = keccak256(_creationCode(config));
        bytes32 digest = keccak256(abi.encodePacked(bytes1(0xff), address(this), deploymentSalt, bytecodeHash));
        return address(uint160(uint256(digest)));
    }

    /// @notice Returns all vaults deployed by the factory.
    function allVaults() external view returns (address[] memory vaults) {
        return _vaults;
    }

    /// @notice Returns the number of deployed vaults.
    function vaultCount() external view returns (uint256) {
        return _vaults.length;
    }

    /// @notice Pauses new vault deployments.
    function pause() external onlyOwner {
        paused = true;
        emit Paused(msg.sender);
    }

    /// @notice Unpauses new vault deployments.
    function unpause() external onlyOwner {
        paused = false;
        emit Unpaused(msg.sender);
    }

    /// @notice Starts a two-step ownership transfer.
    function transferOwnership(address newOwner) external onlyOwner {
        newOwner.validateAddress();
        pendingOwner = newOwner;
        emit OwnershipTransferStarted(owner, newOwner);
    }

    /// @notice Accepts pending factory ownership.
    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert Errors.PendingOwnerMissing();
        address previousOwner = owner;
        owner = msg.sender;
        pendingOwner = address(0);
        emit OwnershipTransferred(previousOwner, msg.sender);
    }

    function _validateConfig(VaultConfig calldata config) internal view {
        address(config.asset).validateAddress();
        config.treasury.validateAddress();
        config.owner.validateAddress();
        if (vaultForAsset[address(config.asset)] != address(0)) revert Errors.DuplicateVault();
    }

    function _deriveSalt(VaultConfig calldata config) internal pure returns (bytes32) {
        return keccak256(abi.encode(config.asset, config.owner, config.salt));
    }

    function _creationCode(VaultConfig calldata config) internal pure returns (bytes memory) {
        return abi.encodePacked(
            type(YieldVault).creationCode,
            abi.encode(
                config.asset, config.name, config.symbol, config.treasury, config.depositCap, config.withdrawalCap
            )
        );
    }
}
