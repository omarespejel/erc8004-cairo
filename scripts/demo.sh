#!/usr/bin/env bash
set -euo pipefail

# Demo runner for ERC-8004 Starknet registries.
# Requires: sncast, a funded account, and an RPC URL.

RPC_URL="${SNCAST_RPC_URL:-}"
ACCOUNT="${SNCAST_ACCOUNT:-}"

if [[ -z "${RPC_URL}" || -z "${ACCOUNT}" ]]; then
  echo "Set SNCAST_RPC_URL and SNCAST_ACCOUNT first."
  exit 1
fi

echo "Building contracts..."
scarb build

echo "Declaring contracts..."
IDENTITY_CLASS_HASH=$(sncast declare --contract-name IdentityRegistry | awk '/class hash/ {print $NF}')
REPUTATION_CLASS_HASH=$(sncast declare --contract-name ReputationRegistry | awk '/class hash/ {print $NF}')
VALIDATION_CLASS_HASH=$(sncast declare --contract-name ValidationRegistry | awk '/class hash/ {print $NF}')
HELPERS_CLASS_HASH=$(sncast declare --contract-name EncodingHelpers | awk '/class hash/ {print $NF}')

echo "Deploying IdentityRegistry..."
IDENTITY_ADDR=$(sncast deploy \
  --class-hash "${IDENTITY_CLASS_HASH}" \
  --constructor-calldata "ERC-8004 Agents" "AGENT" "" | awk '/contract address/ {print $NF}')

echo "Deploying ReputationRegistry..."
REPUTATION_ADDR=$(sncast deploy \
  --class-hash "${REPUTATION_CLASS_HASH}" \
  --constructor-calldata "${IDENTITY_ADDR}" | awk '/contract address/ {print $NF}')

echo "Deploying ValidationRegistry..."
VALIDATION_ADDR=$(sncast deploy \
  --class-hash "${VALIDATION_CLASS_HASH}" \
  --constructor-calldata "${IDENTITY_ADDR}" | awk '/contract address/ {print $NF}')

echo "Deploying EncodingHelpers..."
HELPERS_ADDR=$(sncast deploy \
  --class-hash "${HELPERS_CLASS_HASH}" \
  --constructor-calldata | awk '/contract address/ {print $NF}')

echo "Registering agent..."
AGENT_ID=$(sncast invoke --contract-address "${IDENTITY_ADDR}" \
  --function register_with_hash \
  --calldata "ipfs://agent-demo" 0x01 0x00 | awk '/result/ {print $NF}')

echo "Computing example keccak hash..."
sncast call --contract-address "${HELPERS_ADDR}" \
  --function keccak_u256s_be \
  --calldata 2 0x01 0x00 0x02 0x00

echo "Computing example starknet_keccak hash..."
sncast call --contract-address "${HELPERS_ADDR}" \
  --function starknet_keccak_u256s_be \
  --calldata 2 0x01 0x00 0x02 0x00

echo "Submitting feedback..."
sncast invoke --contract-address "${REPUTATION_ADDR}" \
  --function give_feedback \
  --calldata "${AGENT_ID}" 90 0 'QUALITY' 'SPEED' 0 0 0

echo "Requesting validation..."
sncast invoke --contract-address "${VALIDATION_ADDR}" \
  --function validation_request \
  --calldata "${ACCOUNT}" "${AGENT_ID}" 0 0x0A 0x00

echo "Done."
