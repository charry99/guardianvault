// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Script, console } from "forge-std/Script.sol";
import { IPayable } from "@reactive/src/interfaces/IPayable.sol";
import { GuardianVault } from "../src/GuardianVault.sol";
import { TestToken } from "../src/TestToken.sol";

/// @notice Step 3 (Base Sepolia): deploy the GuardianVault, fund its stable
///         reserve, deposit a demo position, and fund it with ETH so it can
///         pay callback fees. Requires REACTIVE_ADDR, POSITION_TOKEN_ADDR and
///         STABLE_TOKEN_ADDR.
///         Afterwards run WireReactive (or cast) to set the vault on the
///         reactive contract.
contract DeployVault is Script {
    // Reactive callback proxy on Base Sepolia (dev.reactive.network/origins-and-destinations).
    address internal constant BASE_SEPOLIA_CALLBACK_PROXY = 0x476F44b11F5C942c58f4c8E3d0300E5710743585;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address reactive = vm.envAddress("REACTIVE_ADDR");
        TestToken positionToken = TestToken(vm.envAddress("POSITION_TOKEN_ADDR"));
        TestToken stableToken = TestToken(vm.envAddress("STABLE_TOKEN_ADDR"));

        vm.startBroadcast(pk);

        GuardianVault vault = new GuardianVault{ value: 0.01 ether }(
            IPayable(payable(BASE_SEPOLIA_CALLBACK_PROXY)), reactive, positionToken, stableToken
        );

        address deployer = vm.addr(pk);
        positionToken.mint(deployer, 10 ether);
        stableToken.mint(deployer, 1_000_000 ether);
        positionToken.approve(address(vault), type(uint256).max);
        stableToken.approve(address(vault), type(uint256).max);
        vault.fundReserve(100_000 ether);
        vault.deposit(2 ether);

        vm.stopBroadcast();

        console.log("VAULT_ADDR", address(vault));
    }
}
