# sidecar-contracts

The protocol contract for SIDECAR. One file, no owner, no upgrade.

## What it is

Quadra's launchpad mints the coin, locks the liquidity and pays the launcher **80 % of every
trade's fee** — in **both** of the pool's currencies, so a buy pays in tokenized stock and a sell
pays in SIDECAR. `SidecarVault` is the address that share is handed to.

Once it is handed over it cannot be taken back. Quadra's `setCreatorRecipient(token, recipient)`
may only be called by the recipient currently in force; after the handover that is the vault, and
**the vault contains no code that calls it**. The guarantee is an absence, not a promise.

| | |
|---|---|
| `pull()` | permissionless. Makes Quadra pay out, drains anything a failed push left `owed`, records what arrived. |
| `redeem(amount)` | the only way stock ever leaves. Burns your SIDECAR to `0x…dEaD`, pays your pro-rata slice. Not a sale: no price, no counterparty, no route. |
| `circulating()` | supply − burned − what the vault itself was paid. The pool's balance counts. |
| `backing()` | units of stock behind one whole coin, right now. |

No `owner`, `approve`, `sweep`, `rescue`, `execute`, `upgradeTo`, or `setCreatorRecipient`. A test
asserts each of those selectors is absent.

## Everything here was read off Base, not quoted

Quadra `LaunchFactoryV3` `0x006Da367654a487bb277fe25ff54f0fE0f741377` (verified source):
`CREATOR_SHARE_BPS = 8000`, `REFERRER_SHARE_BPS = 500`, `TOTAL_SUPPLY = 1e27`, `TICK_SPACING = 200`.
The hook `0x0D9DdcC907658E3C61318d0F979F978e600AA880`: `startFee() = 500000` ppm (**50 %**),
`window() = 15` seconds, `FEE_LOW/HIGH = 1 % / 3 %`. The opening tick is **fixed by the pad per
quote stock**, not chosen at launch.

## 🔴 A Coinbase tokenized stock cannot execute in a fork

The code at `NVDAc` is a single byte, `0xEF` — the prefix EIP-3541 reserves and forbids. On the
live chain `eth_call` answers normally; inside a fork the EVM finds an invalid opcode, burns the
whole gas limit and reverts. Four tests failed at ~1.05 billion gas before this was understood.

`vm.etch` does not rescue it: it replaces the code and **keeps the storage**, so a stand-in reads
balances through a layout never written for it.

So the pull path is proven against doubles, and `test_the_pull_path_cannot_be_rehearsed_on_a_fork`
asserts the limit rather than hiding it. The only remaining proof is a real transaction on Base.

## Run

```
forge test                          # 24 tests, 3 suites
forge test --match-path test/Fork.t.sol   # against Base at head
COIN=0x… forge script script/Deploy.s.sol --rpc-url base --broadcast
```

The deploy script deploys the vault and **stops**. It prints the `setCreatorRecipient` command and
does not send it, because that transaction cannot be undone.
