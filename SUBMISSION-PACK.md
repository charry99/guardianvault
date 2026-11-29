# Reactive Omni Buildathon — Submission Pack

**Status: built, tested, deployed live on testnets, and demo loop executed (2026-11-29). NOT submitted. Registration and submission need the user's signed-in DoraHacks browser session.**

## Verified facts (official sources)

- Organizer: Reactive Network. Platform: DoraHacks — https://dorahacks.io/hackathon/reactive-omni-buildathon/detail
- Official announcement: https://blog.reactive.network/reactive-omni-buildathon-thirty-days-to-find-out-what-one-second-buys/ (published 2026-11-04)
- Runs Nov 5 – Dec 5, 2026. DoraHacks event window ends **2026-12-05 20:00 UTC** (= Dec 6, 01:30 IST).
- Prizes: $5,500 denominated in USD, paid in REACT.
  - Every Second Counts: $2,000 first, $250 runner-up
  - Set It and Forget It: $2,000 first, $250 runner-up
  - Reactive Meets AI: $1,000 first
- Our track: **Set It and Forget It** (personal automations, any supported chain; Lasna testnet allowed).
- Judging: Execution, Integration, Usefulness, Craft — each 1–5, judged by the Reactive team.
- Submission requires: public open-source repo link, deployed contract addresses, transaction hashes showing the full origin-event-to-callback loop, demo video under 3 minutes.
- Ground rules: built during the event (prior work only as a dependency); repo public by submission time.
- Fees: none found anywhere (Eventbrite listing shows tickets at 0.0 USD; DoraHacks registration is free; testnet route uses free faucets).
- Eligibility: the official blog says anyone can join; no nationality or age restriction stated. Solo participation is not explicitly stated on the official pages — confirm on the DoraHacks registration form (DoraHacks normally allows solo BUIDLs).

## Project

**Name:** GuardianVault

**One-line pitch:** Set a stop-loss once and walk away — a reactive contract watches the price and protects your position automatically, with no bot running.

**Description (ready to paste):**

GuardianVault is a set-and-forget stop-loss / take-profit guardian for a token position, built for the Set It and Forget It track.

The problem: stop-losses on-chain usually need a keeper bot watching prices around the clock. If the bot dies, the protection dies. GuardianVault replaces the bot with a reactive contract.

How it works: the user deposits a position into GuardianVault on Base Sepolia and sets price bounds once. StopLossReactive on Reactive Lasna subscribes to PriceUpdated events from the price oracle. On every update it compares the price to the bounds. The moment a bound is crossed, it requests a callback through the Reactive system contract, and the Base Sepolia callback proxy calls GuardianVault.executeProtection(), which converts the position to a stable token at the trigger price and pays the owner. The reactive contract then unsubscribes itself, so it stops billing after firing.

The reactive contract is the engine, not an add-on: without it, nothing watches the price and nothing executes. The vault authenticates callbacks with both guards from reactive-lib-omni (onlyServiceProvider + onlyCallbackSender).

Testnet notes, stated plainly: the price source is an owner-updated mock oracle so the demo can move the price on demand (production would subscribe to a real feed's events), and the vault converts against a pre-funded stable reserve (production would route through a DEX). Everything else — subscriptions, react(), callback delivery, guards, payment — is the real Reactive flow.

**Tech stack:** Solidity 0.8.30, Foundry, reactive-lib-omni (official), Reactive Lasna testnet (5318007), Base Sepolia (84532).

**Tests:** 17 Foundry tests, all passing, including the full price-drop → trigger → callback → payout loop against a mock system contract.

## Links

- Repo: local only at `~/workspace/reactive-omni` (git, submodules for forge-std + reactive-lib-omni). **GitHub repo creation needs the user's go-ahead** — the local repo is ready to push as-is.
- Deployed addresses (live 2026-11-29):
  - MockPriceOracle (Base Sepolia): `0xCD2c04edCebd4d6d936B5f6cD670576C46cd7EA9`
  - Position Token POS (Base Sepolia): `0xdD86c162aDDa235e8aFf912c99ea95A4E50af419`
  - Stable Token USD (Base Sepolia): `0x33c7538A6FBDaE79e5F233df63D9A1D1B0f99AD7`
  - GuardianVault (Base Sepolia): `0x98670C1dAD508b03646A4055e09Acfae7cD9C3eA`
  - StopLossReactive (Lasna): `0xCD2c04edCebd4d6d936B5f6cD670576C46cd7EA9`
- Demo loop tx hashes (full origin-event → reactive → callback → payout loop, executed live):
  - Price → $2,600, no trigger (Base Sepolia): `0xc76c7faa17a462848388aac3759397d84188b85484e0e9018020bccb9d1ea718`
  - react() observes, no fire (Lasna): `0x63d57038f2651fce6c822c5462791a283287c27d2bf02dc6b49e3057b4987900`
  - Price → $2,450, breaks stop (Base Sepolia): `0x6c65f9d9c4710bbdcbd1e87979acf3b78f5e5aec25da54f69d8e6f985fd9c889`
  - TriggerFired + callback request (Lasna): `0xfa170da03a94f69db2cfae4f8eaddfa0b9a45d24fd018612e347fc220ea522d0`
  - Callback → payout 4,900 USD to owner (Base Sepolia): `0x95d7dcae729c77d6918a2340fdb6ba996a6011ac28561da781a15365bb540aca`
- Demo video: not recorded yet (script below).

## Testnet deployer wallet

- Address: `0x6a375A533667e41905006405C1a052C7224675EF` (fresh testnet-only keypair; key stored in `~/workspace/reactive-omni/.env`, chmod 600, gitignored — never printed, never committed).
- Funded 2026-11-29 with 0.05 Sepolia ETH. Spent: 0.02 ETH to the lREACT faucet (tx `0xeaa8ef40ba93a364a61e30b44d35166d1f45a62007f146f0ef1fdff5188ef6b6`, received 2.1 lREACT on Lasna) and 0.028 ETH bridged to Base Sepolia via the canonical L1StandardBridge (tx `0x84e8d26d848ec216ff969eb03aee7ada00b540d6516a2a175f302a92591516d2`).
- Remaining after deploy + demo: ~0.002 Sepolia ETH, ~0.018 Base Sepolia ETH, ~1.49 lREACT on Lasna. Reactive contract holds ~0.465 lREACT; vault holds ~0.01 ETH callback funding.

## Steps only the user can do (browser)

1. **Fund the deployer wallet** (any one route):
   - Get Ethereum Sepolia ETH from a free faucet (e.g. https://sepolia-faucet.pk910.de — browser mining, no account; or Google Cloud faucet with a Google account), send ~0.05 ETH to the deployer address, then bridge most of it to Base Sepolia via https://superbridge.app (testnet mode) — or simply ask Muse to run the bridge + faucet commands once the Sepolia ETH lands.
   - Or get Base Sepolia ETH directly from a Base Sepolia faucet (e.g. Coinbase CDP faucet, needs a free CDP account) to the same address.
   - lREACT: once Base Sepolia ETH is in the wallet, Muse can send 0.01 ETH to the Reactive faucet contract on Base Sepolia (`0x2afaFD298b23b62760711756088F75B7409f5967`) to receive 1 lREACT on Lasna. No browser needed for this step.
2. **Create the GitHub repo** (or approve Muse to create it) and push `~/workspace/reactive-omni`. The repo must be public before submission.
3. **Register on DoraHacks** at https://dorahacks.io/hackathon/reactive-omni-buildathon/detail — pick track "Set It and Forget It". Confirm solo entry is accepted on the form.
4. **Submit the BUIDL** with: repo link, deployed contract addresses, tx hashes of the full loop, demo video link. Deadline Dec 5, 2026, 20:00 UTC.

Steps Muse can run headlessly once the wallet is funded: bridge, lREACT faucet call, all four deploy scripts, the demo price moves, and collecting the tx hashes. Just say "funded".

## Demo video script (under 3 minutes)

1. (0:00) "This is GuardianVault. I deposit 2 position tokens and set a stop-loss at $2,500. Then I walk away — no bot running." Show vault state: position 2, protected = false.
2. (0:30) Show the reactive contract on Lasna explorer: subscribed to the oracle, bounds $2,500 / $4,000, funded with lREACT.
3. (0:50) Move the price to $2,600. "Above the stop. Nothing happens." Show lastPrice updated, triggered = false.
4. (1:20) Move the price to $2,450. "Below the stop. Watch." Show the reactive transaction on Lasna, then the callback transaction on Base Sepolia.
5. (2:00) Show the vault: protected = true, execution price $2,450, owner received 4,900 stable tokens. "The position protected itself."
6. (2:30) Close: "Set it once. Forget it. GuardianVault."

Record after live deployment so every screen shows real testnet transactions.

## What is NOT verified yet

- ~~Live loop on real testnets~~ — VERIFIED 2026-11-29: full loop executed on Base Sepolia + Lasna (tx hashes above); payout of 4,900 USD confirmed on-chain.
- Solo entry explicitly (confirm at DoraHacks registration).
- Whether the DoraHacks page shows any eligibility text beyond the official blog (the fetched page text had none).
