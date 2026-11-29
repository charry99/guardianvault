// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { AbstractReactive } from "@reactive/src/base/AbstractReactive.sol";

/// @title StopLossReactive
/// @notice Watches a price oracle on an origin chain and, the moment the price
///         crosses the user's stop-loss or take-profit bound, asks Reactive
///         Network to call `executeProtection` on the user's GuardianVault on
///         the destination chain. No bot, no keeper: set the bounds once and
///         walk away.
/// @dev Deployed on Reactive Network (Lasna testnet for this buildathon
///      entry). Subscribes to `PriceUpdated(int256,uint256)` from the oracle.
///      The trigger is one-shot: after firing, the contract unsubscribes so
///      it stops paying for reactive transactions.
contract StopLossReactive is AbstractReactive {
    /// @notice Reason codes passed to the vault callback. Must match GuardianVault.Reason.
    uint8 internal constant REASON_STOP_LOSS = 1;
    uint8 internal constant REASON_TAKE_PROFIT = 2;

    /// @notice Gas limit for the destination-chain callback.
    uint64 internal constant CALLBACK_GAS_LIMIT = 1_000_000;

    /// @notice topic0 of `PriceUpdated(int256,uint256)`.
    uint256 internal constant PRICE_UPDATED_TOPIC_0 = uint256(keccak256("PriceUpdated(int256,uint256)"));

    address public immutable owner;
    uint256 public immutable originChainId;
    address public immutable oracle;
    uint256 public immutable destinationChainId;

    /// @notice GuardianVault on the destination chain. Set after deployment.
    address public vault;
    /// @notice Fire when price <= stopLossPrice. 0 disables.
    int256 public stopLossPrice;
    /// @notice Fire when price >= takeProfitPrice. 0 disables.
    int256 public takeProfitPrice;
    /// @notice Last price seen from the oracle (8 decimals).
    int256 public lastPrice;
    /// @notice True after the trigger fired. The contract unsubscribes itself.
    bool public triggered;
    /// @notice Price that caused the trigger.
    int256 public triggerPrice;
    /// @notice Reason code that caused the trigger.
    uint8 public triggerReason;
    /// @notice Owner pause switch. While paused, `react` ignores prices.
    bool public paused;

    event BoundsUpdated(int256 stopLossPrice, int256 takeProfitPrice);
    event VaultSet(address indexed vault);
    event PausedSet(bool paused);
    event PriceObserved(int256 price, uint256 originBlock);
    event TriggerFired(int256 price, uint8 reason);

    error NotOwner();
    error VaultNotSet();
    error InvalidBounds();

    /// @param originChainId_ Chain the oracle lives on (e.g. 84532 Base Sepolia).
    /// @param oracle_ Price oracle contract on the origin chain.
    /// @param destinationChainId_ Chain the vault lives on.
    /// @param stopLossPrice_ Initial stop-loss bound (8 decimals), 0 = off.
    /// @param takeProfitPrice_ Initial take-profit bound (8 decimals), 0 = off.
    constructor(
        uint256 originChainId_,
        address oracle_,
        uint256 destinationChainId_,
        int256 stopLossPrice_,
        int256 takeProfitPrice_
    ) payable {
        owner = msg.sender;
        originChainId = originChainId_;
        oracle = oracle_;
        destinationChainId = destinationChainId_;
        _validateBounds(stopLossPrice_, takeProfitPrice_);
        stopLossPrice = stopLossPrice_;
        takeProfitPrice = takeProfitPrice_;
        _subscribe();
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @inheritdoc IReactive
    function react(LogRecord memory log_) external onlySystem {
        if (log_.topic0 != PRICE_UPDATED_TOPIC_0) return;
        if (log_.contractAddress != oracle) return;

        (int256 price,) = abi.decode(log_.data, (int256, uint256));
        lastPrice = price;
        emit PriceObserved(price, log_.blockNumber);

        if (paused || triggered) return;

        uint8 reason = REASON_STOP_LOSS;
        bool crossed = stopLossPrice > 0 && price <= stopLossPrice;
        if (!crossed && takeProfitPrice > 0 && price >= takeProfitPrice) {
            crossed = true;
            reason = REASON_TAKE_PROFIT;
        }
        if (!crossed) return;

        triggered = true;
        triggerPrice = price;
        triggerReason = reason;
        emit TriggerFired(price, reason);

        _requestProtection(price, reason);
        _unsubscribe();
    }

    /// @notice Point the trigger at a GuardianVault. Called once after the
    ///         vault is deployed (it needs this contract's address first).
    function setVault(address vault_) external onlyOwner {
        vault = vault_;
        emit VaultSet(vault_);
    }

    /// @notice Update the bounds. Either may be 0 (disabled), not both.
    function setBounds(int256 stopLossPrice_, int256 takeProfitPrice_) external onlyOwner {
        _validateBounds(stopLossPrice_, takeProfitPrice_);
        stopLossPrice = stopLossPrice_;
        takeProfitPrice = takeProfitPrice_;
        emit BoundsUpdated(stopLossPrice_, takeProfitPrice_);
    }

    /// @notice Pause or resume watching. Pausing unsubscribes (stops billing);
    ///         resuming settles debt first, then resubscribes.
    function setPaused(bool paused_) external payable onlyOwner {
        if (paused_ == paused) return;
        paused = paused_;
        if (paused_) {
            _unsubscribe();
        } else if (!triggered) {
            _coverDebt();
            _subscribe();
        }
        emit PausedSet(paused_);
    }

    /// @notice Settles outstanding debt from this contract's balance.
    function coverDebt() external {
        _coverDebt();
    }

    function _requestProtection(int256 price_, uint8 reason_) internal {
        if (vault == address(0)) revert VaultNotSet();
        bytes memory payload = abi.encodeWithSignature(
            "executeProtection(address,int256,uint8)",
            address(0), // replaced by the proxy with this contract's address
            price_,
            reason_
        );
        SYSTEM.requestCallbackV_1_0(
            ISystemContract.CallbackConfiguration_V_1_0({
                chainId: destinationChainId,
                recipient: vault,
                gasLimit: CALLBACK_GAS_LIMIT,
                payload: payload
            })
        );
    }

    function _subscribe() internal {
        SYSTEM.subscribe(
            originChainId, oracle, PRICE_UPDATED_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    function _unsubscribe() internal {
        SYSTEM.unsubscribe(
            originChainId, oracle, PRICE_UPDATED_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    function _validateBounds(int256 stopLossPrice_, int256 takeProfitPrice_) internal pure {
        if (stopLossPrice_ < 0 || takeProfitPrice_ < 0) revert InvalidBounds();
        if (stopLossPrice_ == 0 && takeProfitPrice_ == 0) revert InvalidBounds();
        if (stopLossPrice_ > 0 && takeProfitPrice_ > 0 && stopLossPrice_ >= takeProfitPrice_) {
            revert InvalidBounds();
        }
    }
}
