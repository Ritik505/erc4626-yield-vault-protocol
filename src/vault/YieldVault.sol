// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20Minimal} from "../interfaces/IERC20Minimal.sol";
import {IYieldVault} from "../interfaces/IYieldVault.sol";
import {Constants} from "../libraries/Constants.sol";
import {Errors} from "../libraries/Errors.sol";
import {FeeLib} from "../libraries/FeeLib.sol";
import {MathLib} from "../libraries/MathLib.sol";
import {ValidationLib} from "../libraries/ValidationLib.sol";

/// @title YieldVault
/// @notice Production-oriented ERC4626 vault with donation-resistant internal accounting.
contract YieldVault is IYieldVault {
    using ValidationLib for address;
    using ValidationLib for uint256;

    uint256 private constant SECONDS_PER_YEAR = 365 days;
    bytes32 private constant PERMIT_TYPEHASH =
        keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");

    IERC20Minimal private immutable _asset;
    uint8 private immutable _decimals;
    bytes32 private immutable _domainSeparator;

    string public name;
    string public symbol;
    address public owner;
    address public pendingOwner;
    address public treasury;
    bool public paused;
    bool public whitelistEnabled;
    uint16 public performanceFeeBps;
    uint16 public managementFeeBps;
    uint256 public depositCap;
    uint256 public withdrawalCap;
    uint256 public highWaterMark;
    uint256 public lastFeeAccrual;
    uint256 public override totalSupply;
    uint256 public managedAssets;

    mapping(address account => uint256 balance) public override balanceOf;
    mapping(address account => uint256 nonce) public nonces;
    mapping(address account => bool allowed) public whitelist;
    mapping(address holder => mapping(address spender => uint256 amount)) public override allowance;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);
    event OwnershipTransferStarted(address indexed previousOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    event EmergencyWithdrawal(address indexed caller, address indexed receiver, uint256 assets);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Errors.Unauthorized();
        _;
    }

    modifier whenNotPaused() {
        if (paused) revert Errors.Paused();
        _;
    }

    uint256 private _locked = 1;

    modifier nonReentrant() {
        if (_locked != 1) revert Errors.ReentrantCall();
        _locked = 2;
        _;
        _locked = 1;
    }

    constructor(
        IERC20Minimal asset_,
        string memory name_,
        string memory symbol_,
        address treasury_,
        uint256 depositCap_,
        uint256 withdrawalCap_
    ) {
        address(asset_).validateAddress();
        treasury_.validateAddress();
        _asset = asset_;
        _decimals = asset_.decimals();
        name = name_;
        symbol = symbol_;
        owner = msg.sender;
        treasury = treasury_;
        depositCap = depositCap_;
        withdrawalCap = withdrawalCap_;
        highWaterMark = Constants.WAD;
        lastFeeAccrual = block.timestamp;
        _domainSeparator = _buildDomainSeparator();
        emit OwnershipTransferred(address(0), msg.sender);
        emit TreasuryUpdated(treasury_);
        emit CapsUpdated(depositCap_, withdrawalCap_);
    }

    /// @notice Returns the underlying ERC20 asset address.
    function asset() external view override returns (address) {
        return address(_asset);
    }

    /// @notice Returns share token decimals.
    function decimals() external view override returns (uint8) {
        return _decimals;
    }

    /// @notice Returns the EIP-712 domain separator for permits.
    function DOMAIN_SEPARATOR() external view returns (bytes32) {
        return _domainSeparator;
    }

    /// @notice Returns internally accounted assets controlled by the vault.
    function totalAssets() public view override returns (uint256) {
        return managedAssets;
    }

    /// @notice Converts assets to shares using downward rounding.
    function convertToShares(uint256 assets) public view override returns (uint256) {
        return _convertToShares(assets, MathLib.Rounding.Down);
    }

    /// @notice Converts shares to assets using downward rounding.
    function convertToAssets(uint256 shares) public view override returns (uint256) {
        return _convertToAssets(shares, MathLib.Rounding.Down);
    }

    /// @notice Maximum assets currently depositable for a receiver.
    function maxDeposit(address receiver) external view override returns (uint256) {
        if (paused || (whitelistEnabled && !whitelist[receiver])) return 0;
        return depositCap > managedAssets ? depositCap - managedAssets : 0;
    }

    /// @notice Maximum shares currently mintable for a receiver.
    function maxMint(address receiver) external view override returns (uint256) {
        uint256 assets = this.maxDeposit(receiver);
        return _convertToShares(assets, MathLib.Rounding.Down);
    }

    /// @notice Maximum assets currently withdrawable by an owner.
    function maxWithdraw(address account) external view override returns (uint256) {
        if (paused) return 0;
        uint256 assets = convertToAssets(balanceOf[account]);
        return withdrawalCap == 0 || assets < withdrawalCap ? assets : withdrawalCap;
    }

    /// @notice Maximum shares currently redeemable by an owner.
    function maxRedeem(address account) external view override returns (uint256) {
        uint256 assets = this.maxWithdraw(account);
        return _convertToShares(assets, MathLib.Rounding.Down);
    }

    /// @notice Previews shares minted by a deposit.
    function previewDeposit(uint256 assets) public view override returns (uint256) {
        return _previewDeposit(assets);
    }

    /// @notice Previews assets required to mint shares.
    function previewMint(uint256 shares) public view override returns (uint256) {
        if (totalSupply == 0) return shares + Constants.MINIMUM_LIQUIDITY;
        return _convertToAssets(shares, MathLib.Rounding.Up);
    }

    /// @notice Previews shares burned by a withdrawal.
    function previewWithdraw(uint256 assets) public view override returns (uint256) {
        return _convertToShares(assets, MathLib.Rounding.Up);
    }

    /// @notice Previews assets returned by a redemption.
    function previewRedeem(uint256 shares) public view override returns (uint256) {
        return convertToAssets(shares);
    }

    /// @notice Deposits assets and mints vault shares to receiver.
    function deposit(uint256 assets, address receiver)
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 shares)
    {
        receiver.validateAddress();
        assets.validateAmount();
        _validateDeposit(receiver, assets);
        _accrueManagementFee();
        shares = _previewDeposit(assets);
        if (shares == 0) revert Errors.InsufficientShares();
        _deposit(msg.sender, receiver, assets, shares);
    }

    /// @notice Mints an exact amount of shares to receiver.
    function mint(uint256 shares, address receiver)
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 assets)
    {
        receiver.validateAddress();
        shares.validateAmount();
        _accrueManagementFee();
        assets = previewMint(shares);
        _validateDeposit(receiver, assets);
        _deposit(msg.sender, receiver, assets, shares);
    }

    /// @notice Withdraws assets to receiver by burning owner shares.
    function withdraw(uint256 assets, address receiver, address account)
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 shares)
    {
        receiver.validateAddress();
        assets.validateAmount();
        _validateWithdraw(assets);
        _accrueManagementFee();
        shares = previewWithdraw(assets);
        _spendAllowance(account, shares);
        _withdraw(receiver, account, assets, shares);
    }

    /// @notice Redeems shares for assets to receiver.
    function redeem(uint256 shares, address receiver, address account)
        external
        override
        nonReentrant
        whenNotPaused
        returns (uint256 assets)
    {
        receiver.validateAddress();
        shares.validateAmount();
        _accrueManagementFee();
        assets = previewRedeem(shares);
        _validateWithdraw(assets);
        _spendAllowance(account, shares);
        _withdraw(receiver, account, assets, shares);
    }

    /// @notice Approves a spender for share transfers.
    function approve(address spender, uint256 amount) external override returns (bool) {
        spender.validateAddress();
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /// @notice Transfers shares to another account.
    function transfer(address to, uint256 amount) external override returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /// @notice Transfers shares using an allowance.
    function transferFrom(address from, address to, uint256 amount) external override returns (bool) {
        _spendShareAllowance(from, msg.sender, amount);
        _transfer(from, to, amount);
        return true;
    }

    /// @notice Approves share allowance by EIP-2612 permit.
    function permit(address holder, address spender, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s)
        external
    {
        if (block.timestamp > deadline) revert Errors.PermitExpired();
        bytes32 digest = _permitDigest(holder, spender, value, deadline);
        if (ecrecover(digest, v, r, s) != holder || holder == address(0)) revert Errors.InvalidSignature();
        allowance[holder][spender] = value;
        emit Approval(holder, spender, value);
    }

    /// @notice Reports externally realized yield and accrues performance fees.
    function reportYield(uint256 gain) external onlyOwner nonReentrant {
        gain.validateAmount();
        if (_asset.balanceOf(address(this)) < managedAssets + gain) revert Errors.InsufficientAssets();
        uint256 feeAssets = FeeLib.calculateFee(gain, performanceFeeBps);
        managedAssets += gain;
        _mintFeeShares(feeAssets);
        _updateHighWaterMark();
        emit YieldReported(msg.sender, gain, feeAssets);
    }

    /// @notice Sends unsolicited tokens to treasury without changing share price.
    function sweepDonations() external onlyOwner nonReentrant returns (uint256 amount) {
        uint256 balance = _asset.balanceOf(address(this));
        if (balance <= managedAssets) return 0;
        amount = balance - managedAssets;
        _safeTransfer(treasury, amount);
    }

    /// @notice Updates vault caps.
    function setCaps(uint256 depositCap_, uint256 withdrawalCap_) external onlyOwner {
        depositCap = depositCap_;
        withdrawalCap = withdrawalCap_;
        emit CapsUpdated(depositCap_, withdrawalCap_);
    }

    /// @notice Updates protocol fee settings.
    function setFees(uint16 performanceFeeBps_, uint16 managementFeeBps_) external onlyOwner {
        if (performanceFeeBps_ > Constants.MAX_FEE_BPS) revert Errors.InvalidFee();
        if (managementFeeBps_ > Constants.MAX_FEE_BPS) revert Errors.InvalidFee();
        _accrueManagementFee();
        performanceFeeBps = performanceFeeBps_;
        managementFeeBps = managementFeeBps_;
        emit FeesUpdated(performanceFeeBps_, managementFeeBps_);
    }

    /// @notice Updates the fee treasury.
    function setTreasury(address treasury_) external onlyOwner {
        treasury_.validateAddress();
        treasury = treasury_;
        emit TreasuryUpdated(treasury_);
    }

    /// @notice Enables or disables deposit whitelisting.
    function setWhitelistEnabled(bool enabled) external onlyOwner {
        whitelistEnabled = enabled;
        emit WhitelistEnabledUpdated(enabled);
    }

    /// @notice Updates a receiver's deposit whitelist status.
    function setWhitelistStatus(address account, bool allowed) external onlyOwner {
        account.validateAddress();
        whitelist[account] = allowed;
        emit WhitelistStatusUpdated(account, allowed);
    }

    /// @notice Pauses user vault actions.
    function pause() external onlyOwner {
        paused = true;
        emit Paused(msg.sender);
    }

    /// @notice Unpauses user vault actions.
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

    /// @notice Accepts pending vault ownership.
    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert Errors.PendingOwnerMissing();
        address previousOwner = owner;
        owner = msg.sender;
        pendingOwner = address(0);
        emit OwnershipTransferred(previousOwner, msg.sender);
    }

    /// @notice Emergency owner withdrawal while paused.
    function emergencyWithdraw(address receiver, uint256 assets) external onlyOwner nonReentrant {
        if (!paused) revert Errors.Paused();
        receiver.validateAddress();
        _validateWithdraw(assets);
        managedAssets -= assets;
        _safeTransfer(receiver, assets);
        emit EmergencyWithdrawal(msg.sender, receiver, assets);
    }

    function _deposit(address caller, address receiver, uint256 assets, uint256 shares) internal {
        if (totalSupply == 0) _mint(address(1), Constants.MINIMUM_LIQUIDITY);
        managedAssets += assets;
        _safeTransferFrom(caller, address(this), assets);
        _mint(receiver, shares);
        _updateHighWaterMark();
        emit Deposit(caller, receiver, assets, shares);
    }

    function _withdraw(address receiver, address account, uint256 assets, uint256 shares) internal {
        if (balanceOf[account] < shares) revert Errors.InsufficientShares();
        managedAssets -= assets;
        _burn(account, shares);
        _safeTransfer(receiver, assets);
        _updateHighWaterMark();
        emit Withdraw(msg.sender, receiver, account, assets, shares);
    }

    function _previewDeposit(uint256 assets) internal view returns (uint256) {
        if (totalSupply == 0) {
            if (assets <= Constants.MINIMUM_LIQUIDITY) return 0;
            return assets - Constants.MINIMUM_LIQUIDITY;
        }
        return _convertToShares(assets, MathLib.Rounding.Down);
    }

    function _convertToShares(uint256 assets, MathLib.Rounding rounding) internal view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return assets;
        return MathLib.mulDiv(assets, supply, managedAssets, rounding);
    }

    function _convertToAssets(uint256 shares, MathLib.Rounding rounding) internal view returns (uint256) {
        uint256 supply = totalSupply;
        if (supply == 0) return shares;
        return MathLib.mulDiv(shares, managedAssets, supply, rounding);
    }

    function _validateDeposit(address receiver, uint256 assets) internal view {
        if (whitelistEnabled && !whitelist[receiver]) revert Errors.NotWhitelisted();
        if (depositCap != 0 && managedAssets + assets > depositCap) revert Errors.CapExceeded();
    }

    function _validateWithdraw(uint256 assets) internal view {
        if (withdrawalCap != 0 && assets > withdrawalCap) revert Errors.CapExceeded();
        if (assets > managedAssets) revert Errors.InsufficientAssets();
    }

    function _spendAllowance(address account, uint256 shares) internal {
        if (msg.sender == account) return;
        _spendShareAllowance(account, msg.sender, shares);
    }

    function _spendShareAllowance(address holder, address spender, uint256 amount) internal {
        uint256 allowed = allowance[holder][spender];
        if (allowed != type(uint256).max) {
            allowance[holder][spender] = allowed - amount;
            emit Approval(holder, spender, allowance[holder][spender]);
        }
    }

    function _accrueManagementFee() internal {
        uint256 elapsed = block.timestamp - lastFeeAccrual;
        lastFeeAccrual = block.timestamp;
        if (elapsed == 0 || managementFeeBps == 0 || managedAssets == 0) return;
        uint256 feeAssets = managedAssets * managementFeeBps * elapsed / Constants.BPS / SECONDS_PER_YEAR;
        uint256 shares = _mintFeeShares(feeAssets);
        emit ManagementFeeAccrued(feeAssets, shares);
    }

    function _mintFeeShares(uint256 feeAssets) internal returns (uint256 shares) {
        shares = FeeLib.assetsToFeeShares(feeAssets, totalSupply, managedAssets);
        if (shares != 0) _mint(treasury, shares);
    }

    function _updateHighWaterMark() internal {
        if (totalSupply == 0) return;
        uint256 sharePrice = MathLib.mulDiv(managedAssets, Constants.WAD, totalSupply, MathLib.Rounding.Down);
        if (sharePrice > highWaterMark) highWaterMark = sharePrice;
    }

    function _mint(address to, uint256 amount) internal {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _burn(address from, uint256 amount) internal {
        balanceOf[from] -= amount;
        unchecked {
            totalSupply -= amount;
        }
        emit Transfer(from, address(0), amount);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        to.validateAddress();
        balanceOf[from] -= amount;
        unchecked {
            balanceOf[to] += amount;
        }
        emit Transfer(from, to, amount);
    }

    function _safeTransfer(address to, uint256 amount) internal {
        (bool success, bytes memory data) = address(_asset).call(abi.encodeCall(IERC20Minimal.transfer, (to, amount)));
        if (!success || (data.length != 0 && !abi.decode(data, (bool)))) revert Errors.InsufficientAssets();
    }

    function _safeTransferFrom(address from, address to, uint256 amount) internal {
        (bool success, bytes memory data) =
            address(_asset).call(abi.encodeCall(IERC20Minimal.transferFrom, (from, to, amount)));
        if (!success || (data.length != 0 && !abi.decode(data, (bool)))) revert Errors.InsufficientAssets();
    }

    function _buildDomainSeparator() internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256(bytes(name)),
                keccak256("1"),
                block.chainid,
                address(this)
            )
        );
    }

    function _permitDigest(address holder, address spender, uint256 value, uint256 deadline)
        internal
        returns (bytes32)
    {
        uint256 nonce = nonces[holder]++;
        return keccak256(
            abi.encodePacked(
                "\x19\x01",
                _domainSeparator,
                keccak256(abi.encode(PERMIT_TYPEHASH, holder, spender, value, nonce, deadline))
            )
        );
    }
}
