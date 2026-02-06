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
use erc8004_starknet::validation_registry::{
    IValidationRegistryDispatcher, IValidationRegistryDispatcherTrait,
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

fn deploy_validation_registry(identity_registry: ContractAddress) -> IValidationRegistryDispatcher {
    let contract = declare("ValidationRegistry");
    let mut constructor_args = array![];
    Serde::serialize(@identity_registry, ref constructor_args);
    let (contract_address, _err) = contract.unwrap().contract_class().deploy(@constructor_args).unwrap();
    IValidationRegistryDispatcher { contract_address }
}

#[test]
#[should_panic(expected: 'NOT_OPERATOR')]
fn test_validation_request_requires_operator() {
    let owner: ContractAddress = 30.try_into().unwrap();
    let attacker: ContractAddress = 31.try_into().unwrap();
    let validator: ContractAddress = 32.try_into().unwrap();
    let identity = deploy_identity_registry();
    let validation = deploy_validation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent-validate");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(validation.contract_address, attacker);
    validation.validation_request(validator, agent_id, 0, u256 { low: 1, high: 0 });
}

#[test]
fn test_validation_request_and_response() {
    let owner: ContractAddress = 33.try_into().unwrap();
    let validator: ContractAddress = 34.try_into().unwrap();
    let identity = deploy_identity_registry();
    let validation = deploy_validation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent-validate-2");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(validation.contract_address, owner);
    let request_hash = u256 { low: 10, high: 0 };
    validation.validation_request(validator, agent_id, 0, request_hash);
    stop_cheat_caller_address(validation.contract_address);

    start_cheat_caller_address(validation.contract_address, validator);
    validation.validation_response(request_hash, 100, 0, u256 { low: 20, high: 0 }, 'ok');
    stop_cheat_caller_address(validation.contract_address);

    let (stored_validator, stored_agent, response, response_hash, tag, _) =
        validation.get_validation_status(request_hash);
    assert(stored_validator == validator, 'VAL_ADDR');
    assert(stored_agent == agent_id, 'VAL_AGENT');
    assert(response == 100, 'VAL_RESPONSE');
    assert(response_hash.low == 20, 'VAL_HASH');
    assert(tag == 'ok', 'VAL_TAG');
}

#[test]
#[should_panic(expected: 'NOT_VALIDATOR')]
fn test_validation_response_requires_validator() {
    let owner: ContractAddress = 35.try_into().unwrap();
    let validator: ContractAddress = 36.try_into().unwrap();
    let attacker: ContractAddress = 37.try_into().unwrap();
    let identity = deploy_identity_registry();
    let validation = deploy_validation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent-validate-3");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(validation.contract_address, owner);
    let request_hash = u256 { low: 11, high: 0 };
    validation.validation_request(validator, agent_id, 0, request_hash);
    stop_cheat_caller_address(validation.contract_address);

    start_cheat_caller_address(validation.contract_address, attacker);
    validation.validation_response(request_hash, 50, 0, u256 { low: 21, high: 0 }, 'bad');
}

#[test]
fn test_get_summary_and_lists() {
    let owner: ContractAddress = 38.try_into().unwrap();
    let validator_a: ContractAddress = 39.try_into().unwrap();
    let validator_b: ContractAddress = 40.try_into().unwrap();
    let identity = deploy_identity_registry();
    let validation = deploy_validation_registry(identity.contract_address);

    start_cheat_caller_address(identity.contract_address, owner);
    let agent_id = identity.register("ipfs://agent-validate-4");
    stop_cheat_caller_address(identity.contract_address);

    start_cheat_caller_address(validation.contract_address, owner);
    let request_a = u256 { low: 101, high: 0 };
    let request_b = u256 { low: 102, high: 0 };
    validation.validation_request(validator_a, agent_id, 0, request_a);
    validation.validation_request(validator_b, agent_id, 0, request_b);
    stop_cheat_caller_address(validation.contract_address);

    start_cheat_caller_address(validation.contract_address, validator_a);
    validation.validation_response(request_a, 80, 0, u256 { low: 201, high: 0 }, 0);
    stop_cheat_caller_address(validation.contract_address);

    start_cheat_caller_address(validation.contract_address, validator_b);
    validation.validation_response(request_b, 60, 0, u256 { low: 202, high: 0 }, 0);
    stop_cheat_caller_address(validation.contract_address);

    let mut validators = array![];
    validators.append(validator_a);
    validators.append(validator_b);
    let (count, avg) = validation.get_summary(agent_id, validators, 0);
    assert(count == 2, 'SUMMARY_COUNT');
    assert(avg == 70, 'SUMMARY_AVG');

    let agent_requests = validation.get_agent_validations(agent_id);
    assert(agent_requests.len() == 2, 'AGENT_REQS');
    let validator_requests = validation.get_validator_requests(validator_a);
    assert(validator_requests.len() == 1, 'VALIDATOR_REQS');
}
