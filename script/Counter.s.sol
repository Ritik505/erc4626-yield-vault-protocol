// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Script} from "forge-std/Script.sol";
import {MockERC20} from "../src/mocks/MockERC20.sol";
import {YieldVault} from "../src/vault/YieldVault.sol";

contract CounterScript is Script {
    MockERC20 public asset;
    YieldVault public vault;

    function setUp() public {}

    function run() public {
        vm.startBroadcast();

        asset = new MockERC20("Mock Asset", "MA", 18);
        vault = new YieldVault(asset, "Protocol Yield Vault", "pyvMA", msg.sender, type(uint256).max, 0);

        vm.stopBroadcast();
    }
}
