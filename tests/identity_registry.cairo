use core::array::ArrayTrait;
use core::byte_array::ByteArray;
use core::serde::Serde;
use core::traits::TryInto;
use openzeppelin::interfaces::erc721::{ERC721ABIDispatcher, ERC721ABIDispatcherTrait};
use snforge_std::{declare, DeclareResultTrait, ContractClassTrait};
use snforge_std::{start_cheat_caller_address, stop_cheat_caller_address};
use starknet::ContractAddress;

use erc8004_starknet::identity_registry::{
    IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait, MetadataBytesEntry, MetadataEntry,
};

fn deploy_identity_registry() -> IIdentityRegistryDispatcher {
    let contract = declare("IdentityRegistry");
    let mut constructor_args = array![];
    let name: ByteArray = "ERC-8004 Agents";
    let symbol: ByteArray = "AGENT";
    let base_uri: ByteArray = "";
    Serde::serialize(@name, ref constructor_args);
    Serde::serialize(@symbol, ref constructor_args);
    Serde::serialize(@base_uri, ref constructor_args);
    let (contract_address, _err) = contract.unwrap().contract_class().deploy(@constructor_args).unwrap();
    IIdentityRegistryDispatcher { contract_address }
}

fn deploy_mock_account(valid: bool) -> ContractAddress {
    let contract = declare("MockAccount");
    let mut constructor_args = array![];
    Serde::serialize(@valid, ref constructor_args);
    let (contract_address, _err) = contract.unwrap().contract_class().deploy(@constructor_args).unwrap();
    contract_address
}

#[test]
fn test_register_sets_uri_and_owner() {
    let owner: ContractAddress = 1.try_into().unwrap();
    let registry = deploy_identity_registry();

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register("ipfs://agent1");
    stop_cheat_caller_address(registry.contract_address);

    let erc721 = ERC721ABIDispatcher { contract_address: registry.contract_address };
    let uri = registry.get_agent_uri(agent_id);
    assert(uri == "ipfs://agent1", 'URI');
    let uri_hash = registry.get_agent_uri_hash(agent_id);
    assert(uri_hash.low == 0 && uri_hash.high == 0, 'URI_HASH_ZERO');
    let token_owner = erc721.owner_of(agent_id);
    assert(token_owner == owner, 'OWNER');
}

#[test]
fn test_register_empty_sets_empty_uri() {
    let owner: ContractAddress = 20.try_into().unwrap();
    let registry = deploy_identity_registry();

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register_empty();
    stop_cheat_caller_address(registry.contract_address);

    let uri = registry.get_agent_uri(agent_id);
    assert(uri == "", 'EMPTY_URI');
    let uri_hash = registry.get_agent_uri_hash(agent_id);
    assert(uri_hash.low == 0 && uri_hash.high == 0, 'EMPTY_HASH');
}

#[test]
#[should_panic(expected: 'NOT_AUTHORIZED')]
fn test_set_agent_uri_requires_owner_or_approved() {
    let owner: ContractAddress = 1.try_into().unwrap();
    let attacker: ContractAddress = 2.try_into().unwrap();
    let registry = deploy_identity_registry();

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register("ipfs://agent1");
    stop_cheat_caller_address(registry.contract_address);

    start_cheat_caller_address(registry.contract_address, attacker);
    registry.set_agent_uri(agent_id, "ipfs://attacker");
}

#[test]
fn test_set_agent_wallet_and_clears_on_transfer() {
    let owner: ContractAddress = 1.try_into().unwrap();
    let new_owner: ContractAddress = 2.try_into().unwrap();
    let registry = deploy_identity_registry();
    let new_wallet = deploy_mock_account(true);

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register("ipfs://agent1");
    let nonce = registry.get_agent_wallet_nonce(agent_id);
    let signature = array![];
    let deadline: u64 = 9_999_999_999;
    registry.set_agent_wallet(agent_id, new_wallet, nonce, deadline, signature);
    let stored_wallet = registry.get_agent_wallet(agent_id);
    assert(stored_wallet == new_wallet, 'WALLET');

    let erc721 = ERC721ABIDispatcher { contract_address: registry.contract_address };
    erc721.transfer_from(owner, new_owner, agent_id);
    stop_cheat_caller_address(registry.contract_address);

    let cleared_wallet = registry.get_agent_wallet(agent_id);
    let zero: ContractAddress = 0.try_into().unwrap();
    assert(cleared_wallet == zero, 'CLEARED');
}

#[test]
fn test_register_with_hash_and_update_hash() {
    let owner: ContractAddress = 3.try_into().unwrap();
    let registry = deploy_identity_registry();
    let hash_a = u256 { low: 11, high: 0 };
    let hash_b = u256 { low: 22, high: 0 };
    let expected_hash = u256 { low: 11, high: 0 };

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register_with_hash("ipfs://agent2", hash_a);
    let stored_hash = registry.get_agent_uri_hash(agent_id);
    assert(stored_hash.low == hash_a.low && stored_hash.high == hash_a.high, 'URI_HASH_A');
    assert(stored_hash.low == expected_hash.low && stored_hash.high == expected_hash.high, 'HASH_MATCH');

    registry.set_agent_uri_hash(agent_id, hash_b);
    let updated_hash = registry.get_agent_uri_hash(agent_id);
    assert(updated_hash.low == hash_b.low && updated_hash.high == hash_b.high, 'URI_HASH_B');
    stop_cheat_caller_address(registry.contract_address);
}

#[test]
fn test_register_with_metadata_entries() {
    let owner: ContractAddress = 21.try_into().unwrap();
    let registry = deploy_identity_registry();
    let mut entries = array![];
    entries.append(MetadataEntry { metadata_key: 'foo', metadata_value: 111 });
    entries.append(MetadataEntry { metadata_key: 'bar', metadata_value: 222 });

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register_with_metadata("ipfs://agent-meta", entries);
    stop_cheat_caller_address(registry.contract_address);

    let foo = registry.get_metadata(agent_id, 'foo');
    let bar = registry.get_metadata(agent_id, 'bar');
    assert(foo == 111, 'META_FOO');
    assert(bar == 222, 'META_BAR');
}

#[test]
fn test_metadata_bytes_roundtrip() {
    let owner: ContractAddress = 22.try_into().unwrap();
    let registry = deploy_identity_registry();
    let value: ByteArray = "hello";

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register("ipfs://agent-bytes");
    registry.set_metadata_bytes(agent_id, 'note', value.clone());
    stop_cheat_caller_address(registry.contract_address);

    let stored = registry.get_metadata_bytes(agent_id, 'note');
    assert(stored == value, 'META_BYTES');
}

#[test]
fn test_register_with_metadata_bytes_entries() {
    let owner: ContractAddress = 23.try_into().unwrap();
    let registry = deploy_identity_registry();
    let mut entries = array![];
    let note: ByteArray = "alpha";
    entries.append(MetadataBytesEntry { metadata_key: 'note', metadata_value: note.clone() });

    start_cheat_caller_address(registry.contract_address, owner);
    let agent_id = registry.register_with_metadata_bytes("ipfs://agent-bytes2", entries);
    stop_cheat_caller_address(registry.contract_address);

    let stored = registry.get_metadata_bytes(agent_id, 'note');
    assert(stored == note, 'META_BYTES_REG');
}
