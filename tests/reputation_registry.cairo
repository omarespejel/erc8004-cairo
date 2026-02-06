use core::array::ArrayTrait;
use core::byte_array::ByteArray;
use core::serde::Serde;
use core::traits::TryInto;
use snforge_std::{declare, DeclareResultTrait, ContractClassTrait};
use snforge_std::{start_cheat_caller_address, stop_cheat_caller_address};
use starknet::ContractAddress;

use erc8004_starknet::identity_registry::{
    IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait,
};
use erc8004_starknet::reputation_registry::{
    IReputationRegistryDispatcher, IReputationRegistryDispatcherTrait,
};

const TAG_QUALITY: felt252 = 'QUALITY';
const TAG_SPEED: felt252 = 'SPEED';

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

fn deploy_reputation_registry(identity_registry: ContractAddress) -> IReputationRegistryDispatcher {
    let contract = declare("ReputationRegistry");
    let mut constructor_args = array![];
    Serde::serialize(@identity_registry, ref constructor_args);
    let (contract_address, _err) = contract.unwrap().contract_class().deploy(@constructor_args).unwrap();
    IReputationRegistryDispatcher { contract_address }
}

#[test]
fn test_give_feedback_and_read() {
    let owner: ContractAddress = 1.try_into().unwrap();
    let client: ContractAddress = 2.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent1");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(reputation.contract_address, client);
    let value: i128 = 90;
    reputation.give_feedback(agent_id, value, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    let (stored_value, stored_decimals, tag1, tag2, revoked) =
        reputation.read_feedback(agent_id, client, 1);
    assert(stored_value == value, 'VALUE');
    assert(stored_decimals == 0, 'DECIMALS');
    assert(tag1 == TAG_QUALITY, 'TAG1');
    assert(tag2 == TAG_SPEED, 'TAG2');
    assert(!revoked, 'REVOKED');
}

#[test]
#[should_panic(expected: 'AGENT_OPERATOR')]
fn test_owner_cannot_give_feedback() {
    let owner: ContractAddress = 1.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent1");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(reputation.contract_address, owner);
    reputation.give_feedback(agent_id, 100, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
}

#[test]
fn test_revoke_feedback() {
    let owner: ContractAddress = 1.try_into().unwrap();
    let client: ContractAddress = 2.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent1");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(reputation.contract_address, client);
    reputation.give_feedback(agent_id, 88, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    reputation.revoke_feedback(agent_id, 1);
    stop_cheat_caller_address(reputation.contract_address);

    let (_, _, _, _, revoked) = reputation.read_feedback(agent_id, client, 1);
    assert(revoked, 'REVOKED');
}

#[test]
fn test_read_feedback_page() {
    let owner: ContractAddress = 4.try_into().unwrap();
    let client: ContractAddress = 5.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent2");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(reputation.contract_address, client);
    reputation.give_feedback(agent_id, 70, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    reputation.give_feedback(agent_id, 80, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    reputation.give_feedback(agent_id, 90, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    let (values, decimals, tag1s, tag2s, revoked) =
        reputation.read_feedback_page(agent_id, client, 2, 2);
    assert(values.len() == 2, 'PAGE_LEN');
    assert(*values.at(0) == 80, 'VAL_2');
    assert(*values.at(1) == 90, 'VAL_3');
    assert(*decimals.at(0) == 0, 'DEC_2');
    assert(*tag1s.at(0) == TAG_QUALITY, 'TAG1_2');
    assert(*tag2s.at(0) == TAG_SPEED, 'TAG2_2');
    assert(!*revoked.at(0), 'REV_2');
}

#[test]
fn test_get_clients_page() {
    let owner: ContractAddress = 6.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent3");
    stop_cheat_caller_address(identity.contract_address);

    let client_a: ContractAddress = 7.try_into().unwrap();
    let client_b: ContractAddress = 8.try_into().unwrap();
    let client_c: ContractAddress = 9.try_into().unwrap();

    start_cheat_caller_address(reputation.contract_address, client_a);
    reputation.give_feedback(agent_id, 75, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    start_cheat_caller_address(reputation.contract_address, client_b);
    reputation.give_feedback(agent_id, 85, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    start_cheat_caller_address(reputation.contract_address, client_c);
    reputation.give_feedback(agent_id, 95, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    let clients = reputation.get_clients_page(agent_id, 2, 2);
    assert(clients.len() == 2, 'CLIENTS_LEN');
    assert(*clients.at(0) == client_b, 'CLIENT_B');
    assert(*clients.at(1) == client_c, 'CLIENT_C');
}

#[test]
fn test_append_response_and_count() {
    let owner: ContractAddress = 10.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent4");
    stop_cheat_caller_address(identity.contract_address);

    let client: ContractAddress = 11.try_into().unwrap();
    start_cheat_caller_address(reputation.contract_address, client);
    reputation.give_feedback(agent_id, 77, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    let responder_a: ContractAddress = 12.try_into().unwrap();
    let responder_b: ContractAddress = 13.try_into().unwrap();

    start_cheat_caller_address(reputation.contract_address, responder_a);
    reputation.append_response(agent_id, client, 1, 0, u256 { low: 1, high: 0 });
    stop_cheat_caller_address(reputation.contract_address);

    start_cheat_caller_address(reputation.contract_address, responder_b);
    reputation.append_response(agent_id, client, 1, 0, u256 { low: 2, high: 0 });
    stop_cheat_caller_address(reputation.contract_address);

    let responders_all = array![];
    let total = reputation.get_response_count(agent_id, client, 1, responders_all);
    assert(total == 2, 'RESP_TOTAL');

    let mut responders = array![];
    responders.append(responder_a);
    let count_a = reputation.get_response_count(agent_id, client, 1, responders);
    assert(count_a == 1, 'RESP_A');
}

#[test]
fn test_get_summary_and_read_all_feedback() {
    let owner: ContractAddress = 14.try_into().unwrap();
    let identity = deploy_identity_registry();
    let reputation = deploy_reputation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent5");
    stop_cheat_caller_address(identity.contract_address);

    let client_a: ContractAddress = 15.try_into().unwrap();
    let client_b: ContractAddress = 16.try_into().unwrap();

    start_cheat_caller_address(reputation.contract_address, client_a);
    reputation.give_feedback(agent_id, 10, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    start_cheat_caller_address(reputation.contract_address, client_b);
    reputation.give_feedback(agent_id, 20, 0, TAG_QUALITY, TAG_SPEED, 0, 0, 0);
    stop_cheat_caller_address(reputation.contract_address);

    let mut clients = array![];
    clients.append(client_a);
    clients.append(client_b);

    let (count, avg, decimals) = reputation.get_summary(agent_id, clients.clone(), 0, 0);
    assert(count == 2, 'SUMMARY_COUNT');
    assert(avg == 15, 'SUMMARY_AVG');
    assert(decimals == 0, 'SUMMARY_DEC');

    let (out_clients, indexes, values, _, _, _, _) =
        reputation.read_all_feedback(agent_id, clients, 0, 0, true);
    assert(out_clients.len() == 2, 'ALL_LEN');
    assert(*indexes.at(0) == 1, 'IDX1');
    assert(*values.at(0) == 10, 'VAL1');
}
