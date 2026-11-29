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

## Deployed addresses (live on testnets, 2026-11-29)

| Contract | Chain | Address | Deploy tx |
| --- | --- | --- | --- |
| MockPriceOracle | Base Sepolia | `0xCD2c04edCebd4d6d936B5f6cD670576C46cd7EA9` | `0x364392429af645c8575b49307232a33af23d32ee5829fb790ebcdc2244c72347` |
| Position Token (POS) | Base Sepolia | `0xdD86c162aDDa235e8aFf912c99ea95A4E50af419` | `0xca1e914e1099a55687132774494075bebd06d76d6ad3390b79e3aaa03ef365fe` |
| Stable Token (USD) | Base Sepolia | `0x33c7538A6FBDaE79e5F233df63D9A1D1B0f99AD7` | `0xf558c941e3c9040a297d4c3ebb59622990bd1c0a34876c58327b36ba6f6edead` |
| GuardianVault | Base Sepolia | `0x98670C1dAD508b03646A4055e09Acfae7cD9C3eA` | `0x8ab8fcc29640044317ef46e96970d4c58fbb3a88588449fed391dd2aec440719` |
| StopLossReactive | Reactive Lasna | `0xCD2c04edCebd4d6d936B5f6cD670576C46cd7EA9` | `0xdab713eb1951bcdc4350496a4dbbfe6b2630236c896bf6dc39819f0b7842ec70` |

(The oracle and the reactive contract share an address because both were the deployer's nonce-0 CREATE on their respective chains.)

Vault wiring (`setVault` on Lasna): `0xe0d597dcb99ba95933897a0a269876bf5187178955b7492fcd81ab05095d461e`

### Demo loop, executed live (2026-11-29)

| Step | Chain | Tx |
| --- | --- | --- |
| Price → $2,600 (above stop, no trigger) | Base Sepolia | `0xc76c7faa17a462848388aac3759397d84188b85484e0e9018020bccb9d1ea718` |
| react() observes $2,600, does not fire | Lasna | `0x63d57038f2651fce6c822c5462791a283287c27d2bf02dc6b49e3057b4987900` |
| Price → $2,450 (breaks the $2,500 stop) | Base Sepolia | `0x6c65f9d9c4710bbdcbd1e87979acf3b78f5e5aec25da54f69d8e6f985fd9c889` |
| react() fires TriggerFired + requests callback | Lasna | `0xfa170da03a94f69db2cfae4f8eaddfa0b9a45d24fd018612e347fc220ea522d0` |
| Callback → executeProtection → owner paid 4,900 USD | Base Sepolia | `0x95d7dcae729c77d6918a2340fdb6ba996a6011ac28561da781a15365bb540aca` |

Verified final state: vault `protected_ = true`, `positionAmount = 0`, `executionPrice = $2,450`; owner stable balance 900,000 → 904,900 USD (2 POS × $2,450); reactive contract `triggered = true` and unsubscribed itself after firing.

## License

MIT
