# SDK Spec (Client Rules)

This document defines client‑side rules for interacting with the registries.

## 1. Metadata Key Encoding

Clients MUST encode metadata keys deterministically:

- If the key is ASCII and <= 31 chars, encode as shortstring.
- Otherwise encode as `starknet_keccak` of the UTF‑8 string.

## 2. URI Encoding

URI fields in events are stored as `felt252`:

- If the URI fits in a shortstring, store it directly.
- Otherwise store `starknet_keccak(uri)` and keep the full URI off‑chain.

## 3. ByteArray Payloads

`set_metadata_bytes` accepts `ByteArray` as defined by the Starknet ABI.
Clients SHOULD use standard Starknet SDK encoding when sending and decoding.

## 4. SNIP‑12 Typed Data for `set_agent_wallet`

Domain:

- `name`: `StarknetAgentRegistry`
- `version`: `1`
- `chainId`: `SN_MAIN` or `SN_SEPOLIA`
- `revision`: `1` (integer)

Message type:

```
SetAgentWallet(
  agentId: u256,
  newWallet: ContractAddress,
  nonce: u128,
  deadline: timestamp
)
```

The `newWallet` account MUST return `VALID` for `is_valid_signature`.

## 5. CAIP‑10 Address Format

Clients SHOULD represent account identifiers as:

- `starknet:SN_MAIN:<address>`
- `starknet:SN_SEPOLIA:<address>`

`SN_GOERLI` may be supported for legacy networks.

## 6. Pagination

For reputation data, clients SHOULD prefer:

- `read_feedback_page`
- `get_clients_page`

Unbounded reads are supported for parity only and should be avoided in
production.

## 7. Off‑Chain Schemas

Clients SHOULD validate off‑chain payloads using:

- `schemas/agent_registration.json`
- `schemas/feedback.json`
- `schemas/validation_request.json`
- `schemas/validation_response.json`

## 8. On‑Chain Hash Helpers

`EncodingHelpers` exposes keccak utilities for `u256` chunks. This is intended
for pre‑packed inputs and on‑chain verification use cases.

### Starknet Keccak Masking

`starknet_keccak` is defined as `keccak256(bytes) & (2^250 - 1)`. The
`EncodingHelpers.starknet_keccak_u256s_*` functions apply this mask to the
keccak output and return a `felt252`.
