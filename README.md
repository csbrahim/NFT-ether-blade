# EtherBlade

**100% on-chain dynamic GameFi NFT** built with Solidity and Foundry.

No IPFS. No external metadata server. SVG artwork and JSON metadata are generated inside the smart contract and served as Base64 data URIs. As a blade levels up, both its **art** and its **on-chain attributes** change, and marketplaces are told to refresh (ERC-4906).

> **Status:** v2 of the contract. The Sepolia deployment and the frontend ABI must be updated (see [Migrating from v1](#migrating-from-v1)).
> **Live (Sepolia, v1):** [`0x45F1514780b8065146426C11f93C0974A880687E`](https://sepolia.etherscan.io/address/0x45F1514780b8065146426C11f93C0974A880687E#code)
> **App (Vercel):** https://nft-ether-blade.vercel.app

## Features

| Feature                | Implementation                                                            |
| ---------------------- | ------------------------------------------------------------------------- |
| **Fully on-chain SVG** | Dynamic vector art built with `string.concat`                             |
| **On-chain metadata**  | OpenSea-compatible JSON as `data:application/json;base64,...`             |
| **Paid leveling**      | `trainBlade(tokenId)` costs `trainingBaseCost × currentLevel` ETH (exact) |
| **Cooldown**           | 1 hour between trainings                                                  |
| **Visual tiers**       | Novice (1-9) · Adept (10-19) · Legendary (20+)                            |
| **Supply controls**    | Immutable `maxSupply`, exact mint price, 10 mints per minter address      |
| **Royalties**          | ERC-2981, default 5%, owner can change up to a hard cap of 10%            |
| **Metadata refresh**   | ERC-4906 `MetadataUpdate` emitted on every level-up                       |
| **Admin safety**       | `Ownable2Step`, `renounceOwnership` disabled, `Pausable`, `withdraw()`    |
| **Tooling**            | Foundry unit, fuzz, invariant and integration tests, deploy scripts       |

## How it works

1. `mintBlade()` with exactly `i_mintPrice` ETH → Level 1 Novice blade (10 ATK).
2. `trainBlade(tokenId)` by the owner or an approved operator, with exactly `getTrainingCost(tokenId)` ETH, once the cooldown has passed → level +1, attack +15.
3. `tokenURI(tokenId)` rebuilds the SVG (colors, glow, rank) and the JSON (Rank, Level, Attack Power) from current stats.
4. Marketplaces render the data URI directly. Nothing off-chain is required.

Attack power is always `10 + 15 × (level − 1)`.

### Tier table

| Level | Rank      | Blade color      |
| ----- | --------- | ---------------- |
| 1-9   | Novice    | Silver `#C0C0C0` |
| 10-19 | Adept     | Cyan `#00E5FF`   |
| 20+   | Legendary | Gold `#FFD700`   |

### Economics (default config)

| Parameter           | Value                                     |
| ------------------- | ----------------------------------------- |
| Mint price          | 0.01 ETH                                  |
| Training cost       | 0.0005 ETH × current level                |
| Level 1 → 100 total | 0.0005 × (1 + 2 + … + 99) = **2.475 ETH** |
| Max supply          | 5000                                      |
| Cooldown            | 1 hour (≥ 99 hours to reach max)          |

## Architecture

```text
ether-blade/
├── src/
│   └── EtherBlade.sol
├── script/
│   ├── DeployEtherBlade.s.sol
│   ├── HelperConfig.s.sol
│   └── Interactions.s.sol
└── test/
    ├── mocks/            # malicious / non-compliant receivers and owners
    ├── unit/
    └── integration/      # script flow + stateful invariant tests
```

## Quickstart

```bash
git clone https://github.com/<your-user>/ether-blade.git
cd ether-blade
make install
make build
make test
```

### Environment

```bash
SEPOLIA_RPC_URL=...
PRIVATE_KEY=...
ETHERSCAN_API_KEY=...
```

```bash
source .env
```

## Tests & coverage

```bash
make test
make test-unit
make test-integration
make coverage
```

| File                 | Lines    | Statements | Branches | Funcs    |
| -------------------- | -------- | ---------- | -------- | -------- |
| `src/EtherBlade.sol` | **100%** | **100%**   | **100%** | **100%** |

Coverage only measures what runs; what the tests _check_ matters more. The suite therefore includes:

- exact `tokenURI` comparison for each tier (not just `length > 0`) and SVG tier-boundary checks at levels 1, 9, 10, 19, 20
- cooldown boundary tests (to the second) and level-cap tests
- re-entrancy through a malicious `onERC721Received` receiver, non-receiver contracts, and an owner that cannot receive ETH
- stateful invariants: supply cap, ETH accounting (`balance + withdrawn == mints + training fees`), `attack == 10 + 15·(level−1)`, `level ≤ 100`, total levels gained equals successful trainings, owner never renounced
- the invariants were mutation-checked: changing the attack step, the level cap or the supply check makes them fail

## Deploy

### Local

```bash
make anvil          # terminal 1
make deploy         # terminal 2
make mint
make train                       # trains token 1
make train TOKEN_ID=2            # if your Makefile forwards env; otherwise: TOKEN_ID=2 make train
```

### Sepolia

```bash
make deploy-sepolia
make mint ARGS="--network sepolia"
make train ARGS="--network sepolia"
```

The deploy script broadcasts from `HelperConfig.deployer`; the key you pass must belong to that address. On mainnet the script reverts until `deployer` is set.

## Migrating from v1

The ABI changed, so the frontend must be updated:

| v1                              | v2                                                          |
| ------------------------------- | ----------------------------------------------------------- |
| `mintBlade{value ≥ price}`      | `mintBlade{value == i_mintPrice}` (overpayment now reverts) |
| `trainBlade(id)` free           | `trainBlade{value: getTrainingCost(id)}(id)`                |
| constructor `(mintPrice)`       | constructor `(mintPrice, maxSupply, trainingBaseCost)`      |
| unused `WithdrawFailed` in mint | removed                                                     |

New read helpers for the UI: `getTrainingCost(id)`, `getMintedCount(addr)`, `i_maxSupply()`, `TRAINING_COOLDOWN()`, `getStats(id).lastTrained` (to show a countdown).
Because the constructor changed, v2 is a **new deployment**: redeploy, verify, and update the address above and in the frontend.

## Security notes

- Only the token owner or an address they approved can train a blade.
- Mint and train require **exact** payment: no refund path, so no ETH is ever sent out during gameplay.
- `mintBlade` follows checks-effects-interactions: state is written before `_safeMint`, which is the last statement. It is also `nonReentrant`.
- `withdraw()` is `onlyOwner` + `nonReentrant` and pulls the full balance to the owner.
- `Ownable2Step` prevents transferring ownership to a wrong address; `renounceOwnership` is disabled so funds and pause control can never be locked.
- Metadata and art are pure view computation built from constants and numbers: no user-controlled strings, so no SVG/JSON injection.
- Max level capped at 100; custom errors everywhere.

## Known limitations

- **Single-owner trust:** the owner can pause minting/training and change the royalty (≤ 10%). There is no timelock or multisig by default; use a multisig as owner in production.
- **Per-wallet cap is a soft limit:** it is per minting address, so one person can use many wallets. Use an allowlist/Merkle mint if fair distribution matters.
- **Pay-to-progress:** progression is gated by ETH and time, not skill. Fine for a demo, a design choice for a real game.
- **Royalties are advisory:** ERC-2981 is honored by marketplaces voluntarily.
- **No randomness:** all blades of a level look identical.
- **Timestamp dependence:** the cooldown uses `block.timestamp` (validators can shift it by seconds, irrelevant for a 1-hour cooldown).
- **Not audited.** Educational / portfolio project. Audit before mainnet use with real value.

## Frontend

An interactive Next.js frontend is in `ether-blade-frontend/`.

```bash
cd ether-blade-frontend
npm install
npm run dev
```

Open http://localhost:3000.

> **Reown / WalletConnect:** if you see `Origin http://localhost:3000 not found on Allowlist`, add `http://localhost:3000` to the allowed origins in the [Reown Cloud Dashboard](https://cloud.reown.com/).

## License

MIT
