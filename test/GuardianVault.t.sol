// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import { Test } from "forge-std/Test.sol";
import { IReactive } from "@reactive/src/interfaces/IReactive.sol";
import { IPayable } from "@reactive/src/interfaces/IPayable.sol";
import { ISystemContract } from "@reactive/src/interfaces/ISystemContract.sol";
import { MockSystem } from "./MockSystem.sol";
import { MockPriceOracle } from "../src/MockPriceOracle.sol";
import { TestToken } from "../src/TestToken.sol";
import { GuardianVault } from "../src/GuardianVault.sol";
import { StopLossReactive } from "../src/StopLossReactive.sol";

contract GuardianVaultTest is Test {
    address internal constant SYSTEM_ADDR = 0x8888888888888888888888888888888888888888;
    uint256 internal constant ORIGIN_CHAIN = 84532; // Base Sepolia
    uint256 internal constant DEST_CHAIN = 84532;

    int256 internal constant START_PRICE = 3000_00000000; // $3,000
    int256 internal constant STOP = 2500_00000000; // $2,500
    int256 internal constant TAKE = 4000_00000000; // $4,000

    MockSystem internal system;
    MockPriceOracle internal oracle;
    TestToken internal positionToken;
    TestToken internal stableToken;
    StopLossReactive internal reactive;
    GuardianVault internal vault;

    address internal owner = address(this);
    address internal proxy = makeAddr("callbackProxy");
    address internal stranger = makeAddr("stranger");

    function setUp() public {
        // Etch the mock system contract at the real system address.
        MockSystem impl = new MockSystem();
        vm.etch(SYSTEM_ADDR, address(impl).code);
        system = MockSystem(payable(SYSTEM_ADDR));

        oracle = new MockPriceOracle(START_PRICE);
        positionToken = new TestToken("Position Token", "POS");
        stableToken = new TestToken("Stable Token", "USD");

        reactive = new StopLossReactive{ value: 1 ether }(ORIGIN_CHAIN, address(oracle), DEST_CHAIN, STOP, TAKE);

        vault = new GuardianVault{ value: 1 ether }(
            IPayable(payable(proxy)), address(reactive), positionToken, stableToken
        );
        reactive.setVault(address(vault));

        // Fund: owner gets position tokens, vault gets a stable reserve.
        positionToken.mint(owner, 10 ether);
        stableToken.mint(owner, 1_000_000 ether);
        positionToken.approve(address(vault), type(uint256).max);
        stableToken.approve(address(vault), type(uint256).max);
        vault.deposit(2 ether);
        vault.fundReserve(100_000 ether);
    }

    // ---------- helpers ----------

    function _priceLog(int256 price_) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chainId: ORIGIN_CHAIN,
            contractAddress: address(oracle),
            topic0: uint256(keccak256("PriceUpdated(int256,uint256)")),
            topic1: 0,
            topic2: 0,
            topic3: 0,
            data: abi.encode(price_, block.timestamp),
            blockNumber: 12345,
            opCode: 1,
            blockHash: 0,
            txHash: 0,
            logIndex: 0
        });
    }

    function _react(int256 price_) internal {
        vm.prank(SYSTEM_ADDR);
        reactive.react(_priceLog(price_));
    }

    // ---------- reactive contract ----------

    function test_SubscribesOnDeploy() public view {
        assertEq(system.subscriptionCount(), 1);
        (uint256 chainId, address contractAddress, uint256 topic0,,,, address subscriber) =
            system.subscriptions(0);
        assertEq(chainId, ORIGIN_CHAIN);
        assertEq(contractAddress, address(oracle));
        assertEq(topic0, uint256(keccak256("PriceUpdated(int256,uint256)")));
        assertEq(subscriber, address(reactive));
    }

    function test_NoTriggerAboveStopLoss() public {
        _react(2800_00000000);
        assertEq(system.callbackCount(), 0);
        assertFalse(reactive.triggered());
        assertEq(reactive.lastPrice(), 2800_00000000);
    }

    function test_StopLossTriggersCallback() public {
        _react(2400_00000000);
        assertTrue(reactive.triggered());
        assertEq(reactive.triggerPrice(), 2400_00000000);
        assertEq(reactive.triggerReason(), 1);
        assertEq(system.callbackCount(), 1);
        assertEq(system.unsubscribeCount(), 1);

        ISystemContract.CallbackConfiguration_V_1_0 memory cb = system.getCallback(0);
        assertEq(cb.chainId, DEST_CHAIN);
        assertEq(cb.recipient, address(vault));
        (address injected, int256 price, uint8 reason) =
            abi.decode(_stripSelector(cb.payload), (address, int256, uint8));
        assertEq(injected, address(0)); // proxy replaces this with the reactive address
        assertEq(price, 2400_00000000);
        assertEq(reason, 1);
    }

    function test_TakeProfitTriggersCallback() public {
        _react(4100_00000000);
        assertTrue(reactive.triggered());
        assertEq(reactive.triggerReason(), 2);
        assertEq(system.callbackCount(), 1);
    }

    function test_OneShotOnly() public {
        _react(2400_00000000);
        _react(2300_00000000);
        assertEq(system.callbackCount(), 1);
    }

    function test_ReactRejectsNonSystemCaller() public {
        vm.prank(stranger);
        vm.expectRevert();
        reactive.react(_priceLog(2400_00000000));
    }

    function test_IgnoresOtherContracts() public {
        IReactive.LogRecord memory log_ = _priceLog(100_00000000);
        log_.contractAddress = stranger;
        vm.prank(SYSTEM_ADDR);
        reactive.react(log_);
        assertEq(system.callbackCount(), 0);
        assertEq(reactive.lastPrice(), 0);
    }

    function test_PauseBlocksTrigger() public {
        reactive.setPaused(true);
        _react(2400_00000000);
        assertEq(system.callbackCount(), 0);
        assertFalse(reactive.triggered());

        reactive.setPaused(false);
        _react(2400_00000000);
        assertEq(system.callbackCount(), 1);
    }

    function test_SetBoundsValidation() public {
        vm.expectRevert(StopLossReactive.InvalidBounds.selector);
        reactive.setBounds(0, 0);
        vm.expectRevert(StopLossReactive.InvalidBounds.selector);
        reactive.setBounds(4000_00000000, 3000_00000000);
        vm.expectRevert(StopLossReactive.InvalidBounds.selector);
        reactive.setBounds(-1, 0);

        reactive.setBounds(2000_00000000, 0);
        assertEq(reactive.stopLossPrice(), 2000_00000000);
        assertEq(reactive.takeProfitPrice(), 0);
    }

    function test_TriggerWithoutVaultReverts() public {
        StopLossReactive bare = new StopLossReactive(ORIGIN_CHAIN, address(oracle), DEST_CHAIN, STOP, 0);
        vm.prank(SYSTEM_ADDR);
        vm.expectRevert(StopLossReactive.VaultNotSet.selector);
        bare.react(_priceLog(2400_00000000));
    }

    // ---------- vault ----------

    function test_DepositAndWithdraw() public {
        assertEq(vault.positionAmount(), 2 ether);
        vault.withdraw();
        assertEq(vault.positionAmount(), 0);
        assertEq(positionToken.balanceOf(owner), 10 ether);
    }

    function test_ExecuteProtectionConvertsAtTriggerPrice() public {
        uint256 stableBefore = stableToken.balanceOf(owner);
        vm.prank(proxy);
        vault.executeProtection(address(reactive), 2400_00000000, 1);

        assertTrue(vault.protected_());
        assertEq(vault.positionAmount(), 0);
        assertEq(vault.executionPrice(), 2400_00000000);
        // 2 tokens * $2,400 = 4,800 stable
        assertEq(stableToken.balanceOf(owner) - stableBefore, 4800 ether);
        assertEq(positionToken.balanceOf(address(vault)), 2 ether);
    }

    function test_ExecuteProtectionRejectsDirectCall() public {
        vm.prank(stranger);
        vm.expectRevert();
        vault.executeProtection(address(reactive), 2400_00000000, 1);
    }

    function test_ExecuteProtectionRejectsWrongReactive() public {
        vm.prank(proxy);
        vm.expectRevert();
        vault.executeProtection(stranger, 2400_00000000, 1);
    }

    function test_ExecuteProtectionOnlyOnce() public {
        vm.startPrank(proxy);
        vault.executeProtection(address(reactive), 2400_00000000, 1);
        vm.expectRevert(GuardianVault.AlreadyProtected.selector);
        vault.executeProtection(address(reactive), 2400_00000000, 1);
        vm.stopPrank();
    }

    function test_ExecuteProtectionInsufficientReserve() public {
        // Drain most of the reserve by funding a second vault scenario:
        // price so high the payout exceeds the 100k reserve.
        vm.prank(proxy);
        vm.expectRevert(
            abi.encodeWithSelector(GuardianVault.InsufficientReserve.selector, 200_000 ether, 100_000 ether)
        );
        vault.executeProtection(address(reactive), 100_000_00000000, 2);
    }

    // ---------- full loop ----------

    function test_FullLoopPriceDropProtectsPosition() public {
        // Price holds above the stop: nothing happens.
        _react(2600_00000000);
        assertEq(system.callbackCount(), 0);

        // Price breaks the stop-loss: reactive contract requests the callback.
        _react(2450_00000000);
        assertEq(system.callbackCount(), 1);

        // The proxy delivers the callback, injecting the reactive address.
        ISystemContract.CallbackConfiguration_V_1_0 memory cb = system.getCallback(0);
        (, int256 price, uint8 reason) = abi.decode(_stripSelector(cb.payload), (address, int256, uint8));

        uint256 stableBefore = stableToken.balanceOf(owner);
        vm.prank(proxy);
        vault.executeProtection(address(reactive), price, reason);

        assertTrue(vault.protected_());
        // 2 tokens * $2,450 = 4,900 stable paid out.
        assertEq(stableToken.balanceOf(owner) - stableBefore, 4900 ether);
        assertEq(vault.positionAmount(), 0);
    }

    function _stripSelector(bytes memory payload_) internal pure returns (bytes memory) {
        bytes memory args = new bytes(payload_.length - 4);
        for (uint256 i = 0; i < args.length; i++) {
            args[i] = payload_[i + 4];
        }
        return args;
    }
}
