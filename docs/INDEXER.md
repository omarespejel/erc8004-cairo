# Indexer Guide

This document defines the event schema and decoding rules for indexing the
ERC‑8004 Starknet registries in this repo.

## Event Sources

### Identity Registry

Events emitted by `IdentityRegistry`:

- `Registered(agent_id, owner, agent_uri)`
- `URIUpdated(agent_id, updated_by, agent_uri)`
- `URIHashUpdated(agent_id, agent_uri_hash)`
- `MetadataSet(agent_id, metadata_key, metadata_value)`
- `MetadataBytesSet(agent_id, metadata_key, metadata_value)`
- `AgentWalletUpdated(agent_id, new_wallet)`
- `AgentWalletCleared(agent_id)`
- ERC‑721 events from the embedded component (`Transfer`, `Approval`,
  `ApprovalForAll`)

### Reputation Registry

- `NewFeedback(agent_id, client_address, feedback_index, value, value_decimals,
  tag1, tag2, endpoint, feedback_uri, feedback_hash)`
- `FeedbackRevoked(agent_id, client_address, feedback_index)`
- `ResponseAppended(agent_id, client_address, feedback_index, responder,
  response_uri, response_hash)`

### Validation Registry

- `ValidationRequest(validator_address, agent_id, request_hash, request_uri)`
- `ValidationResponse(validator_address, agent_id, request_hash, response,
  response_uri, response_hash, tag)`

## Encoding Rules

### URI fields

URI fields are stored as `felt252` in events. Indexers SHOULD interpret them
as follows:

- `0` means “absent”.
- If the felt is a valid shortstring (<=31 ASCII chars), treat it as the URI.
- Otherwise treat it as a `starknet_keccak` commitment to the full URI, which
  MUST be resolved off‑chain using the corresponding payload.

### Metadata keys

Metadata keys are `felt252`. Indexers SHOULD treat them as:

- Shortstring if <=31 ASCII, or
- `starknet_keccak` of the UTF‑8 key string.

### Hash fields

All `*_hash` fields are stored as `u256` and MUST be preserved as full 256‑bit
values. Do NOT truncate to a single felt.

### ByteArray fields

`MetadataBytesSet.metadata_value` uses the Cairo `ByteArray` ABI encoding.
Indexers should decode the ABI field directly using standard Starknet ABI
decoders.

## Recommended Index Tables

- `agents`: agent_id, owner, agent_uri, agent_uri_hash
- `agent_metadata`: agent_id, key, value (felt or bytes)
- `agent_wallets`: agent_id, wallet, updated_at
- `feedback`: agent_id, client, index, value, decimals, tags, revoked
- `feedback_responses`: agent_id, client, index, responder, response_hash
- `validations`: request_hash, validator, agent_id, response, tag, updated_at

## Notes

- ERC‑721 `Transfer` events are the canonical ownership source.
- `AgentWalletCleared` SHOULD be indexed as a wallet reset event.
