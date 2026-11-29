// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { IPayable } from "@reactive/src/interfaces/IPayable.sol";
import { AbstractCallback } from "@reactive/src/base/AbstractCallback.sol";
import { TestToken } from "./TestToken.sol";

/// @title GuardianVault
/// @notice Holds a user's token position on the destination chain and converts
///         it to a stable token automatically when a reactive contract on
///         Reactive Network reports that the price crossed the user's
///         stop-loss or take-profit bound.
/// @dev Callback contract: `executeProtection` is invoked by the Reactive
///      callback proxy. Both guards are applied:
///        - `onlyServiceProvider`: caller must be the callback proxy.
///        - `onlyCallbackSender`: the injected first argument must be the
///          authorized reactive contract.
///      The vault pays for callbacks in this chain's native token, so it must
///      stay funded. The conversion is an internal swap against a stable
///      reserve funded by the owner (testnet demo design; a production
///      version would route through a DEX).
contract GuardianVault is AbstractCallback {
    /// @notice Why protection executed.
    enum Reason {
        None,
        StopLoss,
        TakeProfit
    }

    TestToken public immutable positionToken;
    TestToken public immutable stableToken;
    address public immutable owner;

    /// @notice Position tokens currently held for the owner. Zero after protection executes.
    uint256 public positionAmount;
    /// @notice Stable tokens available to pay out on protection.
    uint256 public stableReserve;
    /// @notice True once protection has executed; the position is closed.
    bool public protected_;
    /// @notice Price (8 decimals) at which protection executed.
    int256 public executionPrice;
    /// @notice Reason protection executed.
    Reason public executionReason;

    event Deposited(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event ReserveFunded(address indexed funder, uint256 amount);
    event ProtectionExecuted(int256 triggerPrice, Reason reason, uint256 positionAmount, uint256 stablePaid);

    error NotOwner();
    error ZeroAmount();
    error NoPosition();
    error AlreadyProtected();
    error InsufficientReserve(uint256 required, uint256 available);
    error InvalidPrice();

    /// @param callbackProxy_ Reactive callback proxy on this chain.
    /// @param callbackSender_ The reactive contract authorized to trigger protection.
    /// @param positionToken_ Token the user holds a position in.
    /// @param stableToken_ Token the position converts into on protection.
    constructor(IPayable callbackProxy_, address callbackSender_, TestToken positionToken_, TestToken stableToken_)
        payable
        AbstractCallback(callbackProxy_, callbackSender_)
    {
        owner = msg.sender;
        positionToken = positionToken_;
        stableToken = stableToken_;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @notice Deposit position tokens into the vault. Requires prior approval.
    function deposit(uint256 amount_) external onlyOwner {
        if (amount_ == 0) revert ZeroAmount();
        if (protected_) revert AlreadyProtected();
        positionToken.transferFrom(msg.sender, address(this), amount_);
        positionAmount += amount_;
        emit Deposited(msg.sender, amount_);
    }

    /// @notice Withdraw the position before protection triggers.
    function withdraw() external onlyOwner {
        if (positionAmount == 0) revert NoPosition();
        uint256 amount = positionAmount;
        positionAmount = 0;
        positionToken.transfer(owner, amount);
        emit Withdrawn(owner, amount);
    }

    /// @notice Fund the stable reserve used to pay out on protection.
    function fundReserve(uint256 amount_) external {
        if (amount_ == 0) revert ZeroAmount();
        stableToken.transferFrom(msg.sender, address(this), amount_);
        stableReserve += amount_;
        emit ReserveFunded(msg.sender, amount_);
    }

    /// @notice Callback entry point. Converts the whole position to stable at
    ///         the trigger price and pays the owner.
    /// @param reactive_ Injected by the callback proxy: the reactive contract
    ///        that requested this callback. Checked by `onlyCallbackSender`.
    /// @param triggerPrice_ Price (8 decimals) that crossed a bound.
    /// @param reason_ 1 = stop-loss, 2 = take-profit.
    function executeProtection(address reactive_, int256 triggerPrice_, uint8 reason_)
        external
        onlyServiceProvider
        onlyCallbackSender(reactive_)
    {
        if (protected_) revert AlreadyProtected();
        if (positionAmount == 0) revert NoPosition();
        if (triggerPrice_ <= 0) revert InvalidPrice();

        uint256 stableOut = (positionAmount * uint256(triggerPrice_)) / 1e8;
        if (stableOut > stableReserve) revert InsufficientReserve(stableOut, stableReserve);

        uint256 closedPosition = positionAmount;
        positionAmount = 0;
        stableReserve -= stableOut;
        protected_ = true;
        executionPrice = triggerPrice_;
        executionReason = Reason(reason_);

        stableToken.transfer(owner, stableOut);
        emit ProtectionExecuted(triggerPrice_, Reason(reason_), closedPosition, stableOut);
    }

    /// @notice Settles outstanding callback debt from the vault's balance.
    function coverDebt() external {
        _coverDebt();
    }
}
