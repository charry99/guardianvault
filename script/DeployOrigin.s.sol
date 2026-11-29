// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { MockPriceOracle } from "../src/MockPriceOracle.sol";
import { TestToken } from "../src/TestToken.sol";

/// @notice Step 1 (Base Sepolia): deploy the price oracle and the two test tokens.
///         Run before DeployReactive, which needs the oracle address.
contract DeployOrigin is Script {
    int256 internal constant START_PRICE = 3000_00000000; // $3,000, 8 decimals

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(pk);

        MockPriceOracle oracle = new MockPriceOracle(START_PRICE);
        TestToken positionToken = new TestToken("Position Token", "POS");
        TestToken stableToken = new TestToken("Stable Token", "USD");

        vm.stopBroadcast();

        console.log("ORACLE_ADDR", address(oracle));
        console.log("POSITION_TOKEN_ADDR", address(positionToken));
        console.log("STABLE_TOKEN_ADDR", address(stableToken));
    }
}
