<p align="center">
  <img src="docs/img/05-what-exists.svg" alt="" width="860">
</p>

<h1 align="center">SIDECAR — contracts</h1>

<p align="center">
  <b>A coin paired with a stock.</b><br>
  Every trade moves real shares, and an agent keeps what it earns in them.
</p>

<p align="center">
  <a href="https://x.com/sidecar_quadra">@sidecar_quadra</a> ·
  Base (8453) · launched through <a href="https://quadracomputer.xyz">Quadra</a> ·
  <b>nothing is deployed</b> · <b>unaudited</b>
</p>

---

## What this is

Quadra's launchpad already mints the coin, locks the liquidity for good, and pays the launcher
**80 % of every trade's fee**. So there is no token to write here. What there is to write is the
address that receives that share — and can never give it back.

`SidecarVault` is one file. No owner, no admin, no pause, no upgrade, no proxy, no sweep, no
rescue, no `approve`. **The whole protocol is what is missing from it.**

## Where a fee goes

![Where one trade's fee goes](docs/img/01-fee-path.svg)

A Uniswap v4 pool pays its fee in whichever currency the swap paid in. The pool is SIDECAR against
a Coinbase tokenized stock, so **a buy leaves stock and a sell leaves SIDECAR** — the vault is paid
in both, and treats the SIDECAR it receives as already out of circulation rather than letting it
back itself.

`collect()` is permissionless: anyone can make the pad pay. `pull()` wraps it and also drains
anything a failed push left in `owed`, in the same transaction.

## The one-way door

![setCreatorRecipient is a one-way door](docs/img/02-one-way-door.svg)

Quadra's `setCreatorRecipient(token, recipient)` may only be called by the recipient **currently in
force**. The launcher points the share at the vault once; from that instant the vault is the only
address Quadra would accept a change from, and the vault contains no code that calls that function.

The irreversibility is therefore not a promise — it is an absence. `test/Fork.t.sol` demonstrates
it against the real factory on Base: after the handover the previous recipient is refused, and so
is the launch's original creator.

## The opening fee

![The opening fee decays from 50 % to the tier over 15 seconds](docs/img/03-fee-schedule.svg)

Not quoted from a description — read out of the hook's own storage at
`0x0D9DdcC907658E3C61318d0F979F978e600AA880`: `startFee() = 500000` ppm, `window() = 15`,
`FEE_LOW = 10000`, `FEE_HIGH = 30000`. It exists so the address that gets into the first block
cannot take the supply at the opening price.

A block explorer prints these pools' fee as `838.86 %`. That is `0x800000`, Uniswap v4's
**dynamic-fee flag** — a sentinel, not a rate.

## Redeeming

![Redeem burns SIDECAR and pays a pro-rata slice of the stock](docs/img/04-redeem.svg)

The only way stock ever leaves. It is **not a sale**: no price is quoted, no counterparty is found,
nothing is routed anywhere. Coin in, stock out, at whatever the pro rata happens to be.

Two decisions worth arguing with:

- **The payout floors.** The dust stays behind and lifts everyone else's backing. A rounding error
  here is only allowed to point in one direction.
- **The pool's balance counts** in the denominator. Most of the supply sits in the locked position
  at launch and anyone can buy it; excluding it would let the first redeemer claim stock that is
  backing coins still on sale. So a redemption pays little early and more as the pool empties.

## The surface

| | |
|---|---|
| `pull()` | permissionless. Collects, drains `owed`, records what **arrived** — measured on the balance, not on what the factory announced. |
| `redeem(n)` | burns `n` SIDECAR to `0x…dEaD`, pays the pro-rata slice. |
| `circulating()` | `totalSupply − balanceOf(dEaD) − balanceOf(vault)` |
| `backing()` | units of stock behind one whole coin, right now |
| `collectedQuote` `redeemedQuote` `burnedCoin` | three counters that only go up |

Absent, and asserted absent by a test: `owner`, `approve`, `sweep`, `rescue`, `execute`,
`upgradeTo`, `transfer`, and `setCreatorRecipient`.

## Read off Base, not quoted

| | |
|---|---|
| `LaunchFactoryV3` | [`0x006Da367654a487bb277fe25ff54f0fE0f741377`](https://basescan.org/address/0x006Da367654a487bb277fe25ff54f0fE0f741377) — verified source |
| hook | [`0x0D9DdcC907658E3C61318d0F979F978e600AA880`](https://basescan.org/address/0x0D9DdcC907658E3C61318d0F979F978e600AA880) — 2,691 bytes |
| v4 PoolManager | [`0x498581fF718922c3f8e6A244956aF099B2652b2b`](https://basescan.org/address/0x498581fF718922c3f8e6A244956aF099B2652b2b) |
| `CREATOR_SHARE_BPS` | 8000 · `REFERRER_SHARE_BPS` 500 · `TOTAL_SUPPLY` 1e27 · `TICK_SPACING` 200 |

The hook's address encodes its permissions in its own low 14 bits: `before_initialize`,
`before_add_liquidity`, `before_swap`, and **neither** `returns_delta` bit — the difference between
a hook that can price a swap and one that can skim it.

## 🔴 A Coinbase tokenized stock cannot execute in a fork

The code at `NVDAc` is a single byte: `0xEF`, the prefix EIP-3541 reserves and forbids an ordinary
deployment from starting with. On the live chain `eth_call` answers normally. Inside a fork the EVM
finds an invalid opcode, burns the whole gas limit and reverts — four tests failed at about
**1.05 billion gas** before this was understood. `vm.etch` does not rescue it either: it replaces
the code and **keeps the storage**.

This is a fork-execution artefact, **not** a composability limit. On Base, NVDAc emits 4,274
`Transfer` logs in 20,000 blocks and its counterparties are contracts — the v4 PoolManager received
NVDAc at block 71,298,770 from another contract and holds 3,144.80 of them.

So the `pull` path is proven against doubles, and `test_the_pull_path_cannot_be_rehearsed_on_a_fork`
asserts the limit instead of hiding it.

## Run it

```sh
forge test                               # 25 tests, 4 suites
forge test --match-path test/Fork.t.sol  # against Base at head
node docs/make-diagrams.mjs              # regenerates every figure above
```

`lib/forge-std` is vendored, so a fresh clone builds with nothing installed.

Every number in the figures is read from [`docs/chain.json`](docs/chain.json), and
`test/Constants.t.sol` forks Base and asserts that file against the live contracts — so if Quadra
ever changes a constant, **the test fails before anyone notices the picture is wrong**.

Deploying: **[RUNBOOK.md](RUNBOOK.md)**. It says in its first line that this is unaudited and that
step 3 cannot be undone by anyone, ever.
