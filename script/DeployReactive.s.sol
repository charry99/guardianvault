// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { StopLossReactive } from "../src/StopLossReactive.sol";
import { MockSystem } from "../test/MockSystem.sol";

/// @notice Step 2 (Reactive Lasna): deploy the reactive contract, funded with
///         lREACT so it can pay for reactive transactions.
///         Requires ORACLE_ADDR from DeployOrigin.
///         Set LOCAL_DRY_RUN=1 to etch a mock system contract for a local
///         anvil simulation (never use with --broadcast).
contract DeployReactive is Script {
    uint256 internal constant BASE_SEPOLIA = 84532;
    int256 internal constant STOP_LOSS = 2500_00000000; // $2,500
    int256 internal constant TAKE_PROFIT = 4000_00000000; // $4,000
    address internal constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address oracle = vm.envAddress("ORACLE_ADDR");

        if (vm.envOr("LOCAL_DRY_RUN", false)) {
            MockSystem mock = new MockSystem();
            vm.etch(SYSTEM_ADDR, address(mock).code);
        }

        vm.startBroadcast(pk);
        StopLossReactive reactive = new StopLossReactive{ value: 0.5 ether }(
            BASE_SEPOLIA, oracle, BASE_SEPOLIA, STOP_LOSS, TAKE_PROFIT
        );
        vm.stopBroadcast();

        console.log("REACTIVE_ADDR", address(reactive));
    }
}
