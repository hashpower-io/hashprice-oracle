# Hashprice Oracle

Trustless on-chain Bitcoin hashprice oracle powered by Bitcoin SPV (Simplified Payment Verification) proofs. Anyone can permissionlessly submit Bitcoin block headers and coinbase merkle proofs directly to the contract. A relayer can delay updates, but cannot set the price, except for the fee-cap limits described below.

## Overview

This repository contains:

- **Smart Contracts** (`/contracts`) — `HashpriceBTC` (BTC-denominated hashprice via SPV) and `HashpriceUSD` (USD-denominated, combines `HashpriceBTC` with a Chainlink BTC/USD feed). Both expose `latestRoundData()` in the `AggregatorV3Interface` shape. `getRoundData()` is not implemented. `HashpriceGlideUSD` is a separate venue helper for the halving; it is not the index.
- **Keeper** (`/keeper`) — Automated bot that relays Bitcoin block headers and coinbase merkle proofs to the on-chain oracle, keeping the hashprice feed current.
- **Subgraph Indexer** (`/indexer`) — A Graph Protocol subgraph that indexes oracle updates and provides historical hashprice data with hourly/daily aggregations.

## Deployments (Base)

| Contract | Address | Decimals |
| --- | --- | --- |
| `HashpriceBTC` | [`0xce4140ec552397dc33461bc9404f5dfc28e42251`](https://basescan.org/address/0xce4140ec552397dc33461bc9404f5dfc28e42251) | 16 |
| `HashpriceUSD` | [`0xe557558a39fb0d81eac683ef5884fb9847ab9584`](https://basescan.org/address/0xe557558a39fb0d81eac683ef5884fb9847ab9584) | 8 |
| Chainlink BTC/USD | [`0x64c911996D3c6aC71f9b455B1E8E7266BcbD848F`](https://basescan.org/address/0x64c911996D3c6aC71f9b455B1E8E7266BcbD848F) | 8 |

Testnet addresses are in [`oracle-abi/deployments.json`](oracle-abi/deployments.json). `HashpriceGlideUSD` is not in that manifest.

## Architecture

```
Bitcoin network
      │  block headers + coinbase merkle proofs
      ▼
  [ keeper ]  ──────────────────────────────────►  [ HashpriceBTC ]
                                                        │
                                          latestRoundData() → hashprice in BTC
                                                        │
                                                        ▼
                                                  [ HashpriceUSD ]
                                                        │  ▲
                                          latestRoundData() │
                                                        │  └─── [ Chainlink BTC/USD ]
                                                        │         (any AggregatorV3Interface)
                                                        ▼
                                          latestRoundData() → hashprice in USD
```

### HashpriceBTC

`HashpriceBTC` is a Bitcoin SPV contract. It keeps the last `BLOCK_BUFFER_SIZE` (64) accepted headers' hash, timestamp, `nBits` and height, and verifies each new coinbase with a merkle proof. A bad off-chain source can withhold a block, but cannot make the contract accept an invalid one.

Each submitted block provides:

- An **80-byte block header**, from which the contract extracts difficulty target, timestamp, and previous block hash, and verifies proof-of-work
- A **non-witness coinbase transaction** and merkle proof. The proof must place that transaction as the first leaf, and the transaction must be coinbase-shaped (one input, null prevout)

The contract takes the subsidy from the block height, fees from the coinbase total minus that subsidy, and difficulty from the header. It computes hashprice — the expected revenue per petahash per day — using a 144-block Simple Moving Average over fees, like the [Luxor hashprice index](https://luxor.tech/hashprice). Until 144 blocks have been accepted, the average is over the blocks seen so far. Each block's fee enters that average capped at 4× the current average (see below).

#### Differences from the Luxor hashprice index

Luxor computes its index from a full Bitcoin node and averages the 144-block fees after dropping those at or below the 5th and at or above the 95th percentile. `HashpriceBTC` differs in how it keeps outliers out:

- **Fee cap instead of a trimmed mean.** The contract only sees the header and the coinbase, so it cannot tell a real fee from a consensus-invalid coinbase (one Bitcoin nodes reject, which Luxor never sees) or a fee a miner pays to itself. Each block's fee therefore counts at most `FEE_CAP_MULTIPLIER` (4) × the window's current average, with a floor of `MIN_FEE_CAP` (0.1 BTC). This keeps the average a constant-cost running sum; a trimmed mean would need the window re-sorted on every block.
- **Effect on the value.** In normal conditions the two agree closely: on April 2026 Bitcoin mainnet blocks the cap clips nothing, while the trim lowers hashprice by about 0.04%. A single 1,000 BTC fake fee moves the capped value by about 0.02%. A sudden, sustained fee surge enters the capped average more slowly: a 20× jump that stays is under-counted by up to about 2.2% of hashprice and catches up within about 200 blocks.
- **Repeated outliers.** The trim drops only 8 blocks per window, so a miner with more than that many blocks a day counts in full. The cap bounds every block: a miner with 10% of the blocks paying itself 50 BTC in each lifts hashprice by about 0.26%. It can only ratchet the average up without limit with more than a quarter of the blocks.

Key properties:

- **Permissionless** — any address can submit headers and proofs; no owner, no admin key
- **Trustless** — the contract rejects any submission that fails PoW or merkle verification; a relayer can delay updates but cannot invent a block. Fee manipulation is bounded by the fee cap above
- **Reorg-aware** — `submitBlocks()` handles chain reorganizations by accepting a heavier chain of headers that replaces the current tip, up to `BLOCK_BUFFER_SIZE` (64) blocks. A deeper reorg leaves no ancestor in the buffer, and the oracle stays stuck until it is redeployed
- **Chainlink-compatible** — `latestRoundData()` returns 1 PH/s per day priced in BTC (16 decimals). `getRoundData()` reverts with `NotImplemented`; history is in events and the subgraph

**Why SPV?** SPV verification requires only 80-byte block headers and a merkle path — no full node, no trusted oracle, no multisig. The same primitive underpins Bitcoin light clients and cross-chain bridges like BTC Relay.

For a detailed breakdown of every validation check — what is included, what is deliberately excluded, and why — see [docs/BLOCK_VALIDATION.md](docs/BLOCK_VALIDATION.md).

### HashpriceUSD

`HashpriceUSD` is a thin aggregator contract that combines two `AggregatorV3Interface` feeds to produce a USD-denominated hashprice:

```
hashprice (USD) = hashprice (BTC)  ×  BTC/USD price
```

It accepts any `AggregatorV3Interface`-compatible BTC/USD feed at deploy time (Chainlink BTC/USD on Base in production), making it chain-agnostic. Output is 8 decimals. `updatedAt` is the older of the two upstream feeds, so consumers checking staleness always see the bottleneck. `startedAt` is the newer of the two.

`HashpriceBTC`, `HashpriceUSD` and `HashpriceGlideUSD` expose `latestRoundData()`, so a protocol that reads the latest Chainlink price can read these feeds the same way. `getRoundData()` reverts with `NotImplemented` on all three.

### HashpriceGlideUSD

This contract is for the venues, not the listed index. The index drops about half in the block that halves the subsidy, a step known years ahead.
`HashpriceGlideUSD` reads `HashpriceUSD` (and `HashpriceBTC` through it) and gives venues prices
with that scheduled step taken out, leaving the index itself unchanged:

- `postHalvingPrice()`: the index × (subsidy after the next halving + fees) / (subsidy + fees),
  using the live 144-block fee average. At the halving block the new index equals it up to one
  block's change in that average.
- `glidePrice()`: the perps reference. The index until `GLIDE_BLOCKS + GLIDE_END_BLOCKS` blocks
  (1,008 + 144, about 8 days) before the halving, then linear by block down to
  `postHalvingPrice()`, reached 144 blocks before it; the index again once the halving block is
  relayed. The contract's own `latestRoundData()` answers it, with `HashpriceUSD`'s round id and
  timestamps, so perps reads it as its oracle.
- `markRangeAt(expiry)` / `markRangesAt(expiries)`: the futures marks `(low, high, updatedAt)`.
  Dates settling before `halvingEta()` − w are at the index, after `halvingEta()` + w at
  `postHalvingPrice()`, and within the window at both (`low` post-halving, `high` the index);
  w = max(4 days, 10% of the time to the estimate). Venues value longs at `low`, shorts at `high`.
- `latestSchedule()` / `latestMarkAndSchedule()`: the glide's scheduled factor (its share of the
  index: 1 before the glide, about 0.5 at its end), the factor it ends at, and an epoch (the next
  halving height), which perps uses to pay longs the scheduled decline as drift funding.
  `latestMarkAndSchedule()` also returns the glide and `factorFixedUntil`, the time before which
  the factor cannot move (at most 7 days from now and at least 3 days before the glide), so perps
  can skip the read.

Only the subsidy schedule is applied; fees, difficulty and BTC/USD move every price in the same
block. The next halving is recomputed from the oracle height, so later halvings need no redeploy.
Deploy with `scripts/deploy-hashprice-glide-usd.ts` (`HASHPRICE_USD_ADDRESS`).

## Keeper

The keeper monitors the on-chain oracle height against the Bitcoin tip and submits missing blocks as a batch. It runs as the always-on ECS service `svc-oracle-relay-<env>`. See [`keeper/README.md`](keeper/README.md) for setup and configuration.

## Quick Start

### Contracts

```bash
cd contracts
pnpm install
pnpm test
pnpm compile
```

### Keeper

```bash
cd keeper
pnpm install
cp .env.example .env
# fill in .env
pnpm dev
```

### Indexer

```bash
cd indexer
pnpm install
pnpm prepare-local
pnpm codegen
pnpm build
```

### Seed JSON (local history dump)

Regenerate `contracts/seed/` with one command — see [`indexer/SEED.md`](indexer/SEED.md):

```bash
cd indexer
SEED_DAYS=30 pnpm seed:generate
```

## Gas Costs

Current gas numbers are tracked in [`gas-benchmark.md`](./contracts/gas-benchmark.md) and regenerated by running the gas benchmark test:

```bash
cd contracts
npx hardhat test tests/HashpriceBTC/gas-benchmark.test.ts
```

## License

MIT
