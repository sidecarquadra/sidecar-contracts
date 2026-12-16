# SIDECAR — deployment runbook

**Unaudited.** 25 tests across 4 suites is not an audit, and the `setCreatorRecipient` call at
step 3 cannot be undone by anyone, ever. Read the vault's address back before you send it.

## 0 · Facts you will need

| | |
|---|---|
| Chain | Base, **chain id 8453** |
| Quadra `LaunchFactoryV3` | `0x006Da367654a487bb277fe25ff54f0fE0f741377` |
| Quadra hook | `0x0D9DdcC907658E3C61318d0F979F978e600AA880` |
| Uniswap v4 PoolManager | `0x498581fF718922c3f8e6A244956aF099B2652b2b` |
| Creator share | 8000 bps = **80 %**, pushed in **both** pool currencies |
| Opening fee | 500000 ppm (**50 %**) decaying to the tier over **15 s** |
| Tiers | 1 % or 3 %, chosen once at launch |
| Supply | 1e27, minted by the pad, nobody can mint more |

Constructor: `SidecarVault(IQuadra factory, IERC20 coin)` — **two arguments**. The stock is *not*
one of them; it is read off `factory.launches(coin).quote`, so a typo cannot create a vault that
collects one asset and redeems another.

## 1 · Launch SIDECAR on Quadra

You do this, on quadracomputer.xyz. **You type the name and the ticker, not me.** Pick the quote
stock and the 1 % or 3 % tier there. Write down the coin address the pad gives you.

## 2 · Deploy the vault

```sh
cd ~/sidecar-contracts
export COIN=0xYOUR_SIDECAR_COIN_ADDRESS
export PK=0xYOUR_DEPLOYER_KEY

forge script script/Deploy.s.sol \
  --rpc-url https://mainnet.base.org \
  --chain-id 8453 \
  --private-key $PK \
  --broadcast
```

It prints the vault address and **stops**. Check it before going on:

```sh
VAULT=0xTHE_ADDRESS_IT_PRINTED
cast call $VAULT "COIN()(address)"  --rpc-url https://mainnet.base.org   # must equal $COIN
cast call $VAULT "QUOTE()(address)" --rpc-url https://mainnet.base.org   # must be your stock
cast code $VAULT --rpc-url https://mainnet.base.org | wc -c              # must not be 2
```

## 3 · Hand the share over — ONCE, FOREVER

Sent by the address that is **currently** the recipient (the launcher).

```sh
cast send 0x006Da367654a487bb277fe25ff54f0fE0f741377 \
  "setCreatorRecipient(address,address)" \
  $COIN $VAULT \
  --rpc-url https://mainnet.base.org --chain-id 8453 --private-key $PK
```

After this, no address on earth can move the destination again — including yours, and including
the vault's, because the vault has no code that calls it.

## 4 · Verify it landed

```sh
cast call 0x006Da367654a487bb277fe25ff54f0fE0f741377 \
  "launches(address)((address,address,address,address,uint24,int24,address))" $COIN \
  --rpc-url https://mainnet.base.org
# field 2 (creatorRecipient) must be $VAULT

cast send $VAULT "pull()" --rpc-url https://mainnet.base.org --private-key $PK
cast call $VAULT "collectedQuote()(uint256)" --rpc-url https://mainnet.base.org
cast call $VAULT "backing()(uint256)"        --rpc-url https://mainnet.base.org
```

## 5 · Publish the source

```sh
forge verify-contract $VAULT src/SidecarVault.sol:SidecarVault \
  --chain-id 8453 --watch \
  --constructor-args $(cast abi-encode "c(address,address)" \
      0x006Da367654a487bb277fe25ff54f0fE0f741377 $COIN)
```

## What can still go wrong

- **It is unaudited.** The redemption maths, the two-asset handling and the rounding have tests and
  invariants, not a review.
- `pull()` cannot be rehearsed on a fork (the stock is `0xEF`, see the README), so step 4 is the
  first time that path runs for real. It is permissionless and costs only gas.
- A redemption pays little while the pool still holds most of the supply, by design. That is not a
  bug; `circulating()` counts the pool because those coins are still on sale.
