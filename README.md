# ERC-4626 Yield Vault Protocol

A production-oriented, ERC-4626-compatible yield vault built in Solidity and tested with Foundry. The protocol accepts an ERC-20 asset, mints transferable vault shares, and maintains donation-resistant internal asset accounting.

This repository focuses on the parts of vault design that matter in practice: deterministic deployment, secure share pricing, fee accrual, operational controls, and adversarial test coverage.

## Highlights

- ERC-4626 deposit, mint, withdraw, redeem, preview, conversion, and max-value flows
- ERC-20-compatible vault shares with approvals and `transferFrom`
- EIP-2612-style `permit` support for signature-based approvals
- Donation-resistant `managedAssets` accounting
- Minimum locked liquidity to reduce first-depositor share-inflation risk
- Management and performance fee support, with fee shares minted to a treasury
- Deposit and withdrawal caps, pausing, receiver whitelisting, and emergency withdrawal
- Two-step ownership transfers for vaults and the factory
- CREATE2-based deterministic vault deployment through `VaultFactory`
- Unit, fuzz, invariant, and targeted security tests

## Architecture

```text
Users / Integrators
       │
       │ deposit · mint · withdraw · redeem
       ▼
┌───────────────────────────────────────────────────────┐
│                       YieldVault                        │
│  ERC-4626 accounting · ERC-20 shares · EIP-2612 permit │
│  caps · whitelist · pause · fees · owner controls      │
└───────────────────────────────────────────────────────┘
       │                         │
       │                         ├── Fee treasury
       ▼                         │    (fee shares)
Underlying ERC-20 asset           │
       │                          │
       └── managedAssets ─────────┘

VaultFactory ── CREATE2 ──> YieldVault instances
```

`YieldVault` uses internally tracked `managedAssets` for `totalAssets()` rather than the token balance of the contract. As a result, an unsolicited token transfer does not change the asset/share exchange rate. The vault owner can sweep excess donated tokens to the configured treasury.

## Core Contracts

| Contract              | Responsibility                                                                  |
|-----------------------|---------------------------------------------------------------------------------|
| YieldVault.sol        | ERC-4626-compatible vault: share token, fees, safety controls, and permit logic |
| VaultFactory.sol      | Deploys canonical vault per asset using CREATE2; tracks deployments             |
| VaultAccounting.sol   | Asset/share conversion, cap validation, and managed-asset accounting helpers    |
| VaultStorage.sol      | Namespaced, upgrade-friendly storage layout for modular vault components        |
| FeeManager.sol        | Management/performance fee calculation with high-water-mark support             |
| SharePriceOracle.sol  | Internal share-price validation helpers: staleness, bounds, deviation checks    |
| MockERC20.sol         | Test token used by the suite                                                    |


## ERC-4626 User Flows

| Intent                          | Function                                           | Outcome                                           |
|---------------------------------|----------------------------------------------------|---------------------------------------------------|
| Deposit a known amount of assets| deposit(assets, receiver)                          | Mints calculated shares to receiver                |
| Mint an exact number of shares  | mint(shares, receiver)                             | Pulls the required assets and mints shares         |
| Withdraw a known asset amount   | withdraw(assets, receiver, owner)                  | Burns the required shares                          |
| Redeem an exact number of shares| redeem(shares, receiver, owner)                    | Burns shares and transfers calculated assets       |
| Obtain a quote                  | previewDeposit, previewMint, previewWithdraw, previewRedeem | Returns expected result without modifying state |


The vault’s shares are ERC-20 tokens and can be transferred or approved for delegated operations. Third parties use the owner's share allowance when calling `withdraw` or `redeem` on their behalf.

## Security Model

### Donation resistance

The vault reports `managedAssets`, not `asset.balanceOf(address(vault))`, as `totalAssets()`. Direct donations therefore do not artificially increase the share price or dilute a later depositor. Any token balance above `managedAssets` can be recovered by the owner with `sweepDonations()` and sent to the treasury.

### First-depositor protection

On first deposit, `MINIMUM_LIQUIDITY` shares are locked at `address(1)`. The initial depositor must contribute more than this amount. Keeping these shares permanently locked reduces the risk of a share-inflation attack around an empty vault.

### Operational controls

- Owner-controlled pause/unpause for user vault actions
- Optional receiver whitelist for deposits and mints
- Configurable deposit and per-operation withdrawal caps
- Non-reentrant deposit, mint, withdraw, redeem, yield-report, donation-sweep, and emergency-withdraw paths
- Two-step ownership transfer to avoid accidental ownership loss
- Emergency asset withdrawal is available only while the vault is paused

### Fees

Fee rates use basis points (`10_000 = 100%`) and are capped by `MAX_FEE_BPS` (`2_000`, or 20%). Management fees accrue over elapsed time; performance fees are applied when the owner reports realized yield. Fees are represented as newly minted vault shares for the treasury.

## Factory Deployment

`VaultFactory` deploys one vault per asset. It derives a CREATE2 salt from the asset address, nominated vault owner, and caller-provided salt. This allows an integration to calculate a vault address before deployment.

```solidity
VaultFactory.VaultConfig memory config = VaultFactory.VaultConfig({
    asset: underlyingToken,
    name: "Protocol Yield Vault",
    symbol: "pyvTOKEN",
    treasury: treasury,
    owner: vaultOwner,
    depositCap: type(uint256).max,
    withdrawalCap: 0,
    salt: bytes32(0)
});

address predicted = factory.predictVaultAddress(config);
address vault = factory.createVault(config);
assert(vault == predicted);
```

After deployment, the factory starts a two-step ownership transfer. The nominated vault owner must call `acceptOwnership()` on the new vault.



## Project Structure

```text
erc-4626-yield-vault-protocol/
├── src/
│   ├── interfaces/
│   │   ├── IERC20Minimal.sol          # Minimal ERC-20 interface used by the vault
│   │   └── IYieldVault.sol            # ERC-4626-compatible vault interface and events
│   ├── libraries/
│   │   ├── Constants.sol              # BPS, WAD, fee limit, and minimum-liquidity constants
│   │   ├── Errors.sol                 # Custom protocol errors
│   │   ├── FeeLib.sol                 # Fee and fee-share calculations
│   │   ├── MathLib.sol                # Full-precision math and rounding helpers
│   │   └── ValidationLib.sol          # Address and amount validation helpers
│   ├── mocks/
│   │   └── MockERC20.sol              # ERC-20 test asset
│   └── vault/
│       ├── YieldVault.sol             # Primary vault implementation
│       ├── VaultFactory.sol           # CREATE2 vault deployment and registry
│       ├── VaultAccounting.sol        # Reusable vault-accounting module
│       ├── VaultStorage.sol           # Namespaced modular storage layer
│       ├── FeeManager.sol             # Fee accrual module
│       └── SharePriceOracle.sol       # Share-price validation module
├── test/
│   ├── unit/vault/
│   │   ├── YieldVault.t.sol           # Main vault behavior tests
│   │   ├── VaultFactory.t.sol         # Factory deployment tests
│   │   ├── VaultAccounting.t.sol      # Accounting module tests
│   │   ├── VaultStorage.t.sol         # Storage module tests
│   │   ├── FeeManager.t.sol           # Fee calculation tests
│   │   └── SharePriceOracle.t.sol     # Oracle validation tests
│   ├── fuzz/
│   │   ├── DepositFuzz.t.sol          # Deposit edge-case fuzz tests
│   │   ├── MintRedeemFuzz.t.sol       # Mint/redeem fuzz tests
│   │   └── WithdrawFuzz.t.sol         # Withdrawal fuzz tests
│   ├── invariant/
│   │   ├── TotalAssetsInvariant.t.sol # Asset-accounting invariants
│   │   └── ShareAccountingInvariant.t.sol # Share-accounting invariants
│   └── security/
│       ├── AccessControl.t.sol        # Privileged-operation tests
│       ├── DonationAttack.t.sol       # Direct-donation attack regression test
│       └── ShareInflation.t.sol       # First-depositor inflation defense test
├── script/
│   └── Counter.s.sol                  # Foundry script placeholder
├── lib/
│   └── forge-std/                     # Foundry standard library
├── foundry.toml                       # Foundry compiler and build configuration
├── foundry.lock                       # Dependency lockfile
└── README.md
```

## Important Configuration

| Setting             | Meaning                                                                 |
|---------------------|-------------------------------------------------------------------------|
| depositCap          | Maximum managed assets accepted by the vault; 0 means no cap in helpers |
| withdrawalCap       | Maximum assets withdrawable per operation; 0 disables the per‑operation limit |
| performanceFeeBps   | Fee on owner‑reported yield, in basis points                            |
| managementFeeBps    | Annualized fee accrued over time, in basis points                       |
| treasury            | Recipient of fee shares and swept donations                             |
| whitelistEnabled    | Enables receiver‑level access control for deposits and mints            |


## Testing Strategy

The test suite is organized by the type of assurance it provides:

- **Unit tests** validate individual vault, factory, accounting, storage, fee, and oracle behaviors.
- **Fuzz tests** exercise deposits, mint/redeem operations, and withdrawals over broad input ranges.
- **Invariant tests** check that asset and share accounting retain their core properties across stateful sequences.
- **Security tests** cover direct-donation resistance, first-depositor inflation protection, and access-control boundaries.

## Production Notes

This implementation is a strong protocol engineering exercise, but deployment with real assets should follow a complete security process: independent audit, formal review of fee economics, operational key management, monitoring, incident-response planning, and comprehensive integration testing. In particular, any production yield strategy must define how realized gains and losses are reported into `managedAssets`.

---

## Author

**Ritik Verma**  
Blockchain Engineer  
Focused on DeFi vulnerabilities, oracle design, and layered defense mechanisms

---
