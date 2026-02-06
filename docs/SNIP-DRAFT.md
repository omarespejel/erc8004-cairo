---
snip: TBD
title: ERC-8004 Registries on Starknet
status: Draft
type: Standards Track
category: SRC
authors: TBD
discussions-to: TBD
created: 2026-02-01
---

# SNIP: ERC-8004 Registries on Starknet

## Abstract

This document proposes a Starknet adaptation of ERC-8004 registries for agent
identity and reputation. It defines Starknet-specific requirements for typed
data signatures, address formatting, and hash representations, while preserving
the core ERC-8004 semantics. The Validation Registry is intentionally excluded
from this draft and will be version-gated pending stabilization.

## Motivation

ERC-8004 provides a minimal registry framework for agent discovery and
trust signals. Starknet can benefit from a compatible registry layer while
leveraging SNIP-12 signatures and Starknet-native account validation. A
standardized adaptation reduces fragmentation and improves interoperability
across agent tooling on Starknet.

## Rationale

- ERC-721 semantics provide transferable ownership and standard approvals.
- SNIP-12 ensures Starknet-native signature verification for wallet control.
- Hash commitments preserve integrity for off-chain metadata without on-chain bloat.
- Pagination prevents unbounded reads and improves composability.

## Specification

### 1. Identity Registry

#### 1.1 ERC-721 Base

- The Identity Registry MUST implement the Starknet ERC-721 interface
  (ERC-721 semantics via the Cairo ERC721 component) and SRC5 for interface
  detection.
- Each agent MUST be represented by a unique `agent_id` (token ID).
- The ERC-721 owner is the agent owner.

#### 1.2 Agent URI

- Each agent MUST have an `agent_uri` that resolves to an agent registration
  file (format aligned with ERC-8004).
- `set_agent_uri` MUST be callable only by the owner or an approved operator.
- Implementations MUST store `agent_uri_hash` (u256) as an integrity commitment
  to the off-chain registration payload.
- Implementations MUST provide a `register_empty()` overload that registers
  an agent with an empty URI.
- Implementations SHOULD provide a `register_with_metadata(...)` overload to
  batch metadata entries at registration time.

#### 1.3 Agent Wallet

- `agent_wallet` represents the address that receives payments or acts as
  a payment identity.
- `agent_wallet` MUST be cleared on transfer to a new owner.
- `set_agent_wallet` MUST validate the new wallet’s control with an
  SNIP-12 signature (see Section 3).
- Implementations SHOULD enforce `nonce` and `deadline` to prevent replay.

#### 1.4 On-Chain Metadata

- `set_metadata(agent_id, key, value)` MAY be exposed.
- `set_metadata_bytes(agent_id, key, value)` MUST be exposed for byte payloads.
- `key` SHOULD be a `felt252` (hashed or shortstring), and `value` SHOULD be
  a compact `felt252`.
- The reserved key `agentWallet` MUST NOT be set via `set_metadata`.
- `agentWallet` MUST NOT be set via `set_metadata_bytes`.

#### 1.5 Metadata Key Encoding

- If `metadata_key` is provided as a string, clients MUST encode it as:
  - shortstring when ASCII and <= 31 chars, or
  - `starknet_keccak(utf8(key))` otherwise.

### 2. Reputation Registry

#### 2.1 Feedback Submission

- `give_feedback` MUST accept:
  - `agent_id` (u256)
  - `value` (i128)
  - `value_decimals` (u8, 0..18)
  - `tag1`, `tag2` (felt252)
  - optional URI/hash fields
- The submitter MUST NOT be the owner or approved operator for `agent_id`.

#### 2.2 Feedback Storage

- The on-chain record MUST store only compact fields:
  - `value`, `value_decimals`, `tag1`, `tag2`, `is_revoked`.
- URI and endpoint fields SHOULD be emitted as events rather than stored.
- `feedback_hash` MUST be stored as full 256-bit value (u256 or two felts).

#### 2.2.1 URI Encoding

- URI fields emitted in events are stored as `felt252`.
- If the URI fits in a shortstring, it MUST be stored directly.
- Otherwise the URI MUST be stored as `starknet_keccak(uri)` and the full URI
  MUST be kept off‑chain by indexers.

#### 2.3 Revocation

- The original feedback submitter MUST be able to revoke their feedback by
  index.
- Revoked feedback MUST remain addressable but marked as revoked.

#### 2.4 Responses

- Implementations MUST support appending responses to feedback records.
- Response events MUST include `agent_id`, `client_address`, `feedback_index`,
  `responder`, `response_uri`, and `response_hash`.
- Implementations MUST expose a response count API with optional responder
  filtering.

#### 2.5 Pagination

- Implementations MUST expose a paginated read API for feedback retrieval.
- The API MUST allow `(agent_id, client_address, start_index, limit)` access.

#### 2.6 Summary

- Implementations MUST expose `get_summary` for filtered aggregation.
- `summaryValue` SHOULD be computed as the integer average of included values
  scaled to a common decimal precision.

### 3. Validation Registry (Experimental)

- Implementations MUST expose `validation_request` and `validation_response`
  entry points compatible with ERC-8004.
- Validation records MUST store:
  - `validator_address`, `agent_id`, `response`, `response_hash`, `tag`,
    `last_update`.
- Request and response URIs MUST be emitted in events but are OPTIONAL to store.
- The registry MUST expose:
  - `get_validation_status(request_hash)`
  - `get_summary(agent_id, validator_addresses, tag)`
  - `get_agent_validations(agent_id)`
  - `get_validator_requests(validator_address)`
- This registry MUST be treated as experimental until ERC-8004 v1.1 finalizes.

### 4. SNIP-12 Typed Data (Required)

The `set_agent_wallet` signature MUST follow SNIP-12 revision 1.

#### 3.1 Domain

- `name`: shortstring, e.g. `StarknetAgentRegistry`
- `version`: shortstring, e.g. `1`
- `chainId`: shortstring, e.g. `SN_MAIN`
- `revision`: integer `1` (per SNIP-12 exception)

#### 3.2 Message Type

```
SetAgentWallet(
  agentId: u256,
  newWallet: ContractAddress,
  nonce: u128,
  deadline: timestamp
)
```

The `newWallet` contract MUST return `VALID` from `is_valid_signature`.

### 5. Address Format (CAIP-10)

- Account identifiers SHOULD use the Starknet CAIP-10 format:
  - `starknet:SN_MAIN:<address>`
  - `starknet:SN_SEPOLIA:<address>`
- `SN_GOERLI` MAY be supported for legacy environments.
- The CAIP-10 Starknet namespace is draft and may evolve. Implementations
  MUST document the network identifiers they support.

## Security Considerations

- Replay protection is REQUIRED for `set_agent_wallet` (nonce + deadline).
- `agent_wallet` clearing on transfer prevents stale control claims.
- Sybil resistance is not solved by the registry; client filtering is
  REQUIRED for reputation summaries.
- Hash commitments must preserve full keccak256 output (do not truncate
  to a single felt).

## Validation Registry (Out of Scope)

The Validation Registry is intentionally omitted from this draft and should be
introduced as a versioned extension once the ERC-8004 v1.1 specification
stabilizes.

## Reference Implementation

See:
- `src/identity_registry.cairo`
- `src/reputation_registry.cairo`
- `tests/identity_registry.cairo`
- `tests/reputation_registry.cairo`
