# GuardianVault — Set-and-Forget Stop-Loss Protection

A personal automation for the **Reactive Omni Buildathon** (track: *Set It and Forget It*).

Deposit a token position into the vault, set a stop-loss and/or take-profit price once, and walk away. A reactive contract on Reactive Network watches the price on the origin chain. The moment the price crosses your bound, it triggers a callback on the destination chain that converts your position to a stable token automatically. No bot to keep running, no keeper to pay, no screen to watch.

## How it works

```
Base Sepolia (origin)                Reactive Lasna                 Base Sepolia (destination)
┌──────────────────┐   PriceUpdated  ┌───────────────────┐  callback  ┌──────────────────┐
│ MockPriceOracle  │ ──────────────▶ │  StopLossReactive │ ─────────▶ │   GuardianVault  │
│  setPrice()      │    event        │  react(): price   │  execute-  │  converts the    │
└──────────────────┘                 │  crossed a bound? │  Protection│  position to     │
                                     └───────────────────┘            │  stable, pays    │
                                                                      │  the owner       │
                                                                      └──────────────────┘
```

1. `StopLossReactive` (Lasna) subscribes to `PriceUpdated(int256,uint256)` from the oracle.
2. On every price update, `react()` compares the price against the owner's bounds.
3. On a crossing it requests a callback via `SYSTEM.requestCallbackV_1_0()` and unsubscribes (one-shot, stops billing).
4. The Reactive callback proxy on Base Sepolia calls `GuardianVault.executeProtection()`. The vault checks both guards (`onlyServiceProvider` + `onlyCallbackSender`), converts the position to stable at the trigger price, and pays the owner.

## Contracts

| Contract | Chain | Role |
| --- | --- | --- |
| `src/StopLossReactive.sol` | Reactive Lasna (5318007) | Watches price events, fires the trigger |
| `src/GuardianVault.sol` | Base Sepolia (84532) | Holds the position, executes protection |
| `src/MockPriceOracle.sol` | Base Sepolia | Testnet price source (stands in for a Chainlink-style feed) |
| `src/TestToken.sol` | Base Sepolia | Test ERC-20 with public mint (position + stable) |

Built on the official [`reactive-lib-omni`](https://github.com/Reactive-Network/reactive-lib-omni) (`AbstractReactive`, `AbstractCallback`).

Notes on the testnet design, stated plainly:

- The oracle is owner-updated so the demo can move the price on demand. A production version would subscribe to a real feed's events instead; the reactive contract only cares about the `PriceUpdated` topic.
- The vault converts against a pre-funded stable reserve (internal swap at the trigger price). A production version would route through a DEX.

## Run the tests

```bash
git clone --recurse-submodules <repo>
cd reactive-omni
forge test
```

17 tests cover: subscription on deploy, no-trigger above the stop, stop-loss and take-profit triggers, one-shot behavior, pause/resume, bounds validation, callback payload shape, both vault guards, conversion math, insufficient-reserve revert, and the full price-drop → protection loop. Tests use `test/MockSystem.sol`, a mock of the Reactive system contract etched at `0x8888888888888888888888888888888888888888`.

## Deploy (testnet)

You need: Base Sepolia ETH (deploys + callback funding) and Lasna lREACT (from the [Reactive faucet](https://dev.reactive.network/reactive-mainnet): send Sepolia ETH to the faucet contract, 1 ETH → 100 lREACT).

```bash
export PRIVATE_KEY=0x...        # testnet-only key
export BASE_SEPOLIA_RPC=https://sepolia.base.org
export LASNA_RPC=https://lasna-rpc.rnk.dev/

# 1. Origin chain: oracle + tokens
forge script script/DeployOrigin.s.sol --rpc-url $BASE_SEPOLIA_RPC --broadcast
export ORACLE_ADDR=... POSITION_TOKEN_ADDR=... STABLE_TOKEN_ADDR=...

# 2. Lasna: reactive contract (funded with 0.5 lREACT)
forge script script/DeployReactive.s.sol --rpc-url $LASNA_RPC --broadcast
export REACTIVE_ADDR=...

# 3. Destination chain: vault + demo position
forge script script/DeployVault.s.sol --rpc-url $BASE_SEPOLIA_RPC --broadcast
export VAULT_ADDR=...

# 4. Wire the vault into the reactive contract
forge script script/WireReactive.s.sol --rpc-url $LASNA_RPC --broadcast
```

Deployment order matters: the vault needs the reactive contract's address at construction (immutable), and the reactive contract takes the vault address through a setter afterwards.

## Demo

```bash
# Price above the $2,500 stop-loss: nothing happens
cast send $ORACLE_ADDR "setPrice(int256)" 260000000000 --rpc-url $BASE_SEPOLIA_RPC --private-key $PRIVATE_KEY

# Price breaks the stop-loss: the loop fires on its own
cast send $ORACLE_ADDR "setPrice(int256)" 245000000000 --rpc-url $BASE_SEPOLIA_RPC --private-key $PRIVATE_KEY

# Verify: reactive contract triggered, vault protected, owner paid in stable
cast call $REACTIVE_ADDR "triggered()(bool)" --rpc-url $LASNA_RPC
cast call $VAULT_ADDR "protected_()(bool)" --rpc-url $BASE_SEPOLIA_RPC
cast call $STABLE_TOKEN_ADDR "balanceOf(address)(uint256)" $OWNER --rpc-url $BASE_SEPOLIA_RPC
```

## Deployed addresses

Not deployed yet. Deployment is scripted and dry-run verified locally (anvil + mock system contract); live testnet deployment is pending faucet funds for the deployer wallet. Addresses and transaction hashes will be added here once live.

## License

MIT
