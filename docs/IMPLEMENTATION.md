# ERC-8004 Starknet Implementation (Phase 1)

This repository contains a production-grade Starknet adaptation for the ERC-8004
Identity and Reputation registries, built with a TDD approach.

## Scope

- Identity Registry (ERC-721 based)
- Reputation Registry (feedback signals)
- Validation Registry (experimental parity layer)

## Contract Map

- `src/identity_registry.cairo`
- `src/reputation_registry.cairo`
- `src/mock_account.cairo` (test-only helper)
- `src/validation_registry.cairo`

## Starknet-Specific Decisions

- Identity uses OpenZeppelin ERC-721 component with per-agent URI storage.
- `agent_uri_hash` is stored as a u256 integrity commitment.
- `agentWallet` is stored separately and cleared on transfer.
- `set_agent_wallet` uses SNIP-12 typed data with `nonce` + `deadline` as a
  Starknet-specific extension for replay protection.
- On-chain metadata is stored as `(agent_id, key) -> felt252` for gas efficiency.
  This keeps metadata composable without storing arbitrary bytes on-chain.
- `set_metadata_bytes` supports ByteArray payloads for parity.
- Reputation feedback stores only compact on-chain fields:
  - value, decimals, tag1, tag2, revoked
  - endpoint and feedback URI are passed as felt hashes
  - feedback hash is stored as `u256` (to preserve full keccak256 output)
- Responses are tracked via events with per-feedback response counts.
- Validation registry stores request/response summaries and emits URIs in events.

## Security Notes

- Agent owners or approved operators cannot submit feedback to their own agent.
- Per-agent nonces are enforced for `set_agent_wallet`.
- `agentWallet` is cleared on transfer to prevent stale control claims.

## Test Plan

Run:

```
scarb test
```

Covered behaviors:

- Registering agents and storing agent URI.
- Owner-only URI updates.
- `agentWallet` set/clear with signature validation.
- Feedback submission, readback, revocation, responses, summaries, and pagination.
- Validation request/response flows and summary aggregation.

## Indexing and SDK

- `docs/INDEXER.md` defines event decoding rules.
- `docs/SDK-SPEC.md` defines client‑side encoding rules.
- `schemas/` contains JSON schemas for off‑chain payloads.

## Future SNIP Outline (Draft)

- Define `agent_uri_hash` as a required integrity commitment.
- Adopt CAIP-10 Starknet format for `SN_MAIN` and `SN_SEPOLIA` (draft).
- Define response events and counts in parity with ERC-8004.
- Specify SNIP-12 typed data schema for `set_agent_wallet`.
- Standardize metadata storage format (bytes vs hashed values).
- Version-gate Validation Registry until v1.1 is finalized.
