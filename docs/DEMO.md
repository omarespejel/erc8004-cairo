# Demo Guide (ERC-8004 Starknet)

This demo showcases identity, reputation, and validation flows end‑to‑end on a
local devnet or testnet. It’s designed to be repeatable and audit‑friendly.

## Option A: Local Devnet (recommended for demo)

1. Start a local devnet (Katana or Starknet‑Devnet).
2. Configure `sncast` to use the RPC URL and a funded account.
3. Deploy registries, then run the scripted flow.

You can also use the included script:

```bash
SNCAST_RPC_URL=<RPC_URL> SNCAST_ACCOUNT=<ACCOUNT> ./scripts/demo.sh
```

The script also demonstrates on‑chain keccak and `starknet_keccak` hashing via
the `EncodingHelpers` contract.

### Example flow (sncast CLI)

> Replace `<RPC_URL>` and `<ACCOUNT>` with your local values.

```bash
# Build contracts
scarb build

# Set RPC and account
export SNCAST_RPC_URL="<RPC_URL>"
export SNCAST_ACCOUNT="<ACCOUNT>"

# Declare contracts
sncast declare --contract-name IdentityRegistry
sncast declare --contract-name ReputationRegistry
sncast declare --contract-name ValidationRegistry

# Deploy Identity Registry
sncast deploy --class-hash <IDENTITY_CLASS_HASH> \
  --constructor-calldata "ERC-8004 Agents" "AGENT" ""

# Deploy Reputation Registry (requires identity registry address)
sncast deploy --class-hash <REPUTATION_CLASS_HASH> \
  --constructor-calldata <IDENTITY_ADDRESS>

# Deploy Validation Registry (requires identity registry address)
sncast deploy --class-hash <VALIDATION_CLASS_HASH> \
  --constructor-calldata <IDENTITY_ADDRESS>
```

### Demo interactions

```bash
# Register agent + set URI hash
sncast invoke --contract-address <IDENTITY_ADDRESS> \
  --function register_with_hash \
  --calldata "ipfs://agent-demo" 0x01 0x00

# Give feedback
sncast invoke --contract-address <REPUTATION_ADDRESS> \
  --function give_feedback \
  --calldata <AGENT_ID> 90 0 'QUALITY' 'SPEED' 0 0 0

# Append response
sncast invoke --contract-address <REPUTATION_ADDRESS> \
  --function append_response \
  --calldata <AGENT_ID> <CLIENT_ADDRESS> 1 0 0x02 0x00

# Request validation
sncast invoke --contract-address <VALIDATION_ADDRESS> \
  --function validation_request \
  --calldata <VALIDATOR_ADDRESS> <AGENT_ID> 0 0x0A 0x00

# Submit validation response
sncast invoke --contract-address <VALIDATION_ADDRESS> \
  --function validation_response \
  --calldata 0x0A 0x00 100 0 0x14 0x00 'ok'
```

## Option B: Testnet Demo

Same flow as above, but set `SNCAST_RPC_URL` to Sepolia and use a funded testnet
account. Keep demo transactions low‑value.

## What to Show in the Demo

- Agent registration with URI + hash
- On‑chain metadata update (felt + ByteArray)
- Feedback submission, pagination, and summary
- Response append and response count
- Validation request/response and summary

## Verification Checklist

- `get_agent_uri_hash` returns your commitment.
- `get_summary` returns correct average.
- `get_validation_status` shows validator + response.
