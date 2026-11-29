// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";

/// @title MockSystem
/// @notice Test double for the Reactive system contract. Etched at
///         0x8888888888888888888888888888888888888888 in tests so reactive
///         contracts can subscribe and request callbacks locally.
///         Records every call for assertions. Debt is always zero.
contract MockSystem is ISystemContract {
    struct Subscription {
        uint256 chainId;
        address contractAddress;
        uint256 topic0;
        uint256 topic1;
        uint256 topic2;
        uint256 topic3;
        address subscriber;
    }

    Subscription[] public subscriptions;
    CallbackConfiguration_V_1_0[] public callbacks;
    uint256 public unsubscribeCount;

    receive() external payable {}

    function subscribe(
        uint256 chainId_,
        address contract_,
        uint256 topic0_,
        uint256 topic1_,
        uint256 topic2_,
        uint256 topic3_
    ) external {
        subscriptions.push(
            Subscription({
                chainId: chainId_,
                contractAddress: contract_,
                topic0: topic0_,
                topic1: topic1_,
                topic2: topic2_,
                topic3: topic3_,
                subscriber: msg.sender
            })
        );
    }

    function unsubscribe(uint256, address, uint256, uint256, uint256, uint256) external {
        unsubscribeCount++;
    }

    function requestCallback(CallbackVersion, bytes memory) external {
        revert("MockSystem: use requestCallbackV_1_0");
    }

    function requestCallbackV_1_0(CallbackConfiguration_V_1_0 memory config_) external {
        callbacks.push(config_);
    }

    function debt(address) external pure returns (uint256) {
        return 0;
    }

    function subscriptionCount() external view returns (uint256) {
        return subscriptions.length;
    }

    function callbackCount() external view returns (uint256) {
        return callbacks.length;
    }

    function getCallback(uint256 index_) external view returns (CallbackConfiguration_V_1_0 memory) {
        return callbacks[index_];
    }
}
