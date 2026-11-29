// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { StopLossReactive } from "../src/StopLossReactive.sol";

/// @notice Step 4 (Reactive Lasna): point the reactive contract at the vault.
///         Requires REACTIVE_ADDR and VAULT_ADDR.
contract WireReactive is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        StopLossReactive reactive = StopLossReactive(payable(vm.envAddress("REACTIVE_ADDR")));
        address vault = vm.envAddress("VAULT_ADDR");

        vm.startBroadcast(pk);
        reactive.setVault(vault);
        vm.stopBroadcast();

        console.log("Vault wired:", vault);
    }
}
