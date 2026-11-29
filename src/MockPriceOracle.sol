// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title MockPriceOracle
/// @notice A minimal owner-updated price source for testnet demos.
/// @dev This stands in for a production price feed (e.g. a Chainlink aggregator).
///      It emits `PriceUpdated` on every update so a reactive contract on
///      Reactive Network can subscribe to it. Prices use 8 decimals, matching
///      Chainlink's convention (e.g. 3000_00000000 == $3,000.00).
///      TESTNET ONLY: the price is whatever the owner sets. Never use as a
///      real oracle.
contract MockPriceOracle {
    address public immutable owner;
    int256 public latestPrice;
    uint256 public latestUpdatedAt;

    event PriceUpdated(int256 price, uint256 updatedAt);

    error NotOwner();
    error InvalidPrice();

    constructor(int256 initialPrice_) {
        if (initialPrice_ <= 0) revert InvalidPrice();
        owner = msg.sender;
        latestPrice = initialPrice_;
        latestUpdatedAt = block.timestamp;
        emit PriceUpdated(initialPrice_, block.timestamp);
    }

    /// @notice Set a new price and emit `PriceUpdated`.
    /// @param price_ New price with 8 decimals. Must be positive.
    function setPrice(int256 price_) external {
        if (msg.sender != owner) revert NotOwner();
        if (price_ <= 0) revert InvalidPrice();
        latestPrice = price_;
        latestUpdatedAt = block.timestamp;
        emit PriceUpdated(price_, block.timestamp);
    }
}
