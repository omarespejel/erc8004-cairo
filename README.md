# ERC-8004 Cairo

Starknet implementation of [ERC-8004](https://eips.ethereum.org/EIPS/eip-8004) — on-chain registries for agent identity, reputation, and validation.

> **Note:** This implementation is being integrated into [starknet-agentic](https://github.com/keep-starknet-strange/starknet-agentic). See [issue #54](https://github.com/keep-starknet-strange/starknet-agentic/issues/54) for tracking.

## Contracts

- **IdentityRegistry** — ERC-721 agent registry with metadata, agent wallet linking (SNIP-12 + SRC6), and URI hash verification
- **ReputationRegistry** — feedback system with pagination, revocation, and response tracking
- **ValidationRegistry** — third-party assessment requests and responses (experimental)
- **EncodingHelpers** — on-chain keccak hashing utilities

## Stack

| Dependency | Version |
|-----------|---------|
| Cairo | 2.14.0 |
| OpenZeppelin Cairo | v3.0.0 |
| snforge_std | 0.54.0 |

## Build & Test

```bash
scarb build
snforge test
```

## Demo

```bash
SNCAST_RPC_URL=<RPC_URL> SNCAST_ACCOUNT=<ACCOUNT> ./scripts/demo.sh
```

See [docs/DEMO.md](docs/DEMO.md) for the full walkthrough.

## Docs

- [Implementation Guide](docs/IMPLEMENTATION.md)
- [Indexer Guide](docs/INDEXER.md)
- [SDK Spec](docs/SDK-SPEC.md)
- [SNIP Draft](docs/SNIP-DRAFT.md)
- [JSON Schemas](schemas/)
