# EtherBlade

**100% on-chain dynamic GameFi NFT** built with Solidity and Foundry.

No IPFS. No external metadata server. SVG artwork and JSON metadata are generated inside the smart contract and served as Base64 data URIs. As a blade levels up, both its **art** and its **on-chain attributes** change, and marketplaces are told to refresh (ERC-4906).

> **Live (Sepolia, v2):** [`0x834d0Ed99E65D30dc63D4eE3985Fb66002245719`](https://sepolia.etherscan.io/address/0x834d0Ed99E65D30dc63D4eE3985Fb66002245719#code)
> **App (Vercel):** https://nft-ether-blade.vercel.app
> The previous v1 deployment (`0x45F1…687E`) is deprecated: its ABI is incompatible with the current frontend.

![EtherBlade app](docs/screenshot-app.png)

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

## Deployment (Sepolia)

| Item             | Value                                                                                                                                      |
| ---------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Contract         | [`0x834d0Ed99E65D30dc63D4eE3985Fb66002245719`](https://sepolia.etherscan.io/address/0x834d0Ed99E65D30dc63D4eE3985Fb66002245719)            |
| Deploy tx        | [`0x7e9b660f…c2d8d1`](https://sepolia.etherscan.io/tx/0x7e9b660f3f16e52f5fdeee285b8782e0b51b9b9386d9bf2d9a76e13236c2d8d1) (block 12332139) |
| Owner / deployer | `0xadeBd71604AC927D0ca67BDd99a3f9127192aeC9`                                                                                               |
| Compiler         | Solidity 0.8.30, optimizer 200 runs                                                                                                        |
| Constructor args | `mintPrice = 0.01 ether`, `maxSupply = 5000`, `trainingBaseCost = 0.0005 ether`                                                            |

## Architecture

```text
NFT-ether-blade/
├── src/
│   └── EtherBlade.sol
├── script/
│   ├── DeployEtherBlade.s.sol
│   ├── HelperConfig.s.sol
│   └── Interactions.s.sol
├── test/
│   ├── mocks/            # malicious / non-compliant receivers and owners
│   ├── unit/
│   └── integration/      # script flow + stateful invariant tests
└── ether-blade-frontend/ # Next.js + wagmi + RainbowKit
```

## Quickstart

```bash
git clone https://github.com/csbrahim/NFT-ether-blade.git
cd NFT-ether-blade
make install
make build
make test
```

### Environment

Create a `.env` in the repository root (never commit it). The Makefile loads it automatically:

```bash
SEPOLIA_RPC_URL=...
ETHERSCAN_API_KEY=...
```

Every Sepolia transaction (deploy, mint, train) is signed with an **encrypted Foundry keystore**, so no private key is ever stored in `.env`. Create the keystore once:

```bash
cast wallet import deployer --interactive
```

## Tests & coverage

```bash
make test
make test-unit
make test-integration
make coverage
```

**54 tests, all passing. 100% coverage on `src/EtherBlade.sol`.**

| File                 | Lines            | Statements         | Branches         | Funcs            |
| -------------------- | ---------------- | ------------------ | ---------------- | ---------------- |
| `src/EtherBlade.sol` | **100%** (91/91) | **100%** (118/118) | **100%** (19/19) | **100%** (18/18) |

![Test results](docs/screenshot-tests.png)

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
make train TOKEN_ID=2            # trains another token
```

### Sepolia

```bash
make deploy-sepolia
make mint-sepolia
make train-sepolia TOKEN_ID=1
```

After a redeployment, update `CONTRACT_ADDRESS` at the top of the `Makefile`. The mint price and training cost are read from the contract, so nothing is hardcoded.

The deploy script broadcasts from `HelperConfig.deployer`; the account you sign with must be that address. On mainnet the script reverts until `deployer` is set.

### Verifying on Etherscan

Etherscan sometimes needs a few minutes to index a fresh deployment, so `--verify` inside `make deploy-sepolia` can fail with `Unable to locate ContractCode` even though the deployment succeeded. **Do not redeploy.** Wait a couple of minutes and verify separately:

```bash
make verify-sepolia CONTRACT_ADDRESS=0x834d0Ed99E65D30dc63D4eE3985Fb66002245719
```

which runs:

```bash
forge verify-contract <address> src/EtherBlade.sol:EtherBlade \
  --chain sepolia \
  --etherscan-api-key $ETHERSCAN_API_KEY \
  --constructor-args $(cast abi-encode "constructor(uint256,uint256,uint256)" 10000000000000000 5000 500000000000000) \
  --watch
```

## Frontend

An interactive Next.js frontend is in `ether-blade-frontend/`.

### Environment variables

Create `ether-blade-frontend/.env.local` (next to `package.json`):

```bash
NEXT_PUBLIC_ETHER_BLADE_ADDRESS=0x834d0Ed99E65D30dc63D4eE3985Fb66002245719
```

The contract address is public by design (it is on-chain). Never put private keys, Etherscan keys, or RPC URLs containing API keys behind a `NEXT_PUBLIC_` prefix.

`.env.local` is **not** uploaded to Vercel: add the same variables in **Vercel → Settings → Environment Variables** (Production and Preview) and **redeploy** (`NEXT_PUBLIC_` values are baked in at build time).

### Running the frontend

```bash
cd ether-blade-frontend
npm install
npm run dev
```

Open http://localhost:3000.

### Keeping the ABI in sync

The frontend ABI (`src/config/etherBladeAbi.ts`) is generated from the compiler output, not written by hand. Regenerate it after every contract change:

```bash
make abi
```

### Reown / WalletConnect allowlist

Reown rejects any origin that is not on the allowlist of the project whose id you use (symptom: `Origin ... not found on Allowlist`, HTTP 403, wallets cannot connect, especially on mobile). In the [Reown Cloud Dashboard](https://cloud.reown.com/) add every origin you use, exactly as written (scheme included, no trailing slash):

```text
http://localhost:3000
https://nft-ether-blade.vercel.app
```

The same project id can be shared by several apps as long as each app's domain is on the allowlist. A Reown project id is public by design: it is protected by this domain allowlist.

### Mobile

Phones have no wallet extension, so the app connects through WalletConnect. The most reliable way is to open the site inside your wallet app's built-in browser (MetaMask / Rainbow → Browser), with the wallet on **Sepolia** (test networks must be enabled in the wallet settings).

## Changes from v1

| v1                              | v2                                                          |
| ------------------------------- | ----------------------------------------------------------- |
| `mintBlade{value ≥ price}`      | `mintBlade{value == i_mintPrice}` (overpayment now reverts) |
| `trainBlade(id)` free           | `trainBlade{value: getTrainingCost(id)}(id)`                |
| constructor `(mintPrice)`       | constructor `(mintPrice, maxSupply, trainingBaseCost)`      |
| unused `WithdrawFailed` in mint | removed                                                     |

Read helpers used by the UI: `getTrainingCost(id)`, `getMintedCount(addr)`, `i_maxSupply()`, `TRAINING_COOLDOWN()`, `getStats(id).lastTrained` (for the cooldown countdown).

## Security notes

- Only the token owner or an address they approved can train a blade.
- Mint and train require **exact** payment: there is no refund path, so the contract never sends ETH out during gameplay. The only outgoing ETH is the owner's `withdraw()`.
- `mintBlade` follows checks-effects-interactions: state is written before `_safeMint`, which is the last statement. It is also `nonReentrant`.
- `withdraw()` is `onlyOwner` + `nonReentrant` and pulls the full balance to the owner.
- `Ownable2Step` prevents transferring ownership to a wrong address; `renounceOwnership` is disabled so funds and pause control can never be locked.
- Metadata and art are pure view computation built from constants and numbers: no user-controlled strings, so no SVG/JSON injection.
- Max level capped at 100; custom errors everywhere.
- All Sepolia transactions are signed with an encrypted Foundry keystore, not a private key in `.env`.

## Known limitations

- **Single-owner trust:** the owner can pause minting/training and change the royalty (≤ 10%). There is no timelock or multisig by default; use a multisig as owner in production.
- **Royalty receiver does not follow ownership:** it is set to the deployer at deployment. After an ownership transfer, the new owner must call `setDefaultRoyalty`.
- **Per-wallet cap is a soft limit:** it is per minting address, so one person can use many wallets. Use an allowlist/Merkle mint if fair distribution matters.
- **Pay-to-progress:** progression is gated by ETH and time, not skill. Fine for a demo, a design choice for a real game.
- **Royalties are advisory:** ERC-2981 is honored by marketplaces voluntarily.
- **No randomness:** all blades of a level look identical.
- **No on-chain enumeration:** the contract is not `ERC721Enumerable`, so the UI lists blades by token id (newest first) rather than by owner.
- **Timestamp dependence:** the cooldown uses `block.timestamp` (validators can shift it by seconds, irrelevant for a 1-hour cooldown).
- **Not audited.** Educational / portfolio project. Audit before mainnet use with real value.

## License

MIT
