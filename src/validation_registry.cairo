use starknet::ContractAddress;

#[starknet::interface]
pub trait IValidationRegistry<TContractState> {
    fn validation_request(
        ref self: TContractState,
        validator_address: ContractAddress,
        agent_id: u256,
        request_uri: felt252,
        request_hash: u256
    );
    fn validation_response(
        ref self: TContractState,
        request_hash: u256,
        response: u8,
        response_uri: felt252,
        response_hash: u256,
        tag: felt252
    );
    fn get_validation_status(
        self: @TContractState,
        request_hash: u256
    ) -> (ContractAddress, u256, u8, u256, felt252, u64);
    fn get_summary(
        self: @TContractState,
        agent_id: u256,
        validator_addresses: Array<ContractAddress>,
        tag: felt252
    ) -> (u64, u8);
    fn get_agent_validations(self: @TContractState, agent_id: u256) -> Array<u256>;
    fn get_validator_requests(self: @TContractState, validator_address: ContractAddress) -> Array<u256>;
    fn get_identity_registry(self: @TContractState) -> ContractAddress;
}

#[starknet::contract]
pub mod ValidationRegistry {
    use core::array::ArrayTrait;
    use core::array::SpanTrait;
    use core::traits::TryInto;
    use starknet::{get_block_timestamp, get_caller_address};
    use starknet::storage::*;
    use starknet::ContractAddress;
    use super::IValidationRegistry;
    use super::super::identity_registry::{
        IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait,
    };

    const ERR_NOT_OPERATOR: felt252 = 'NOT_OPERATOR';
    const ERR_NOT_VALIDATOR: felt252 = 'NOT_VALIDATOR';
    const ERR_REQUEST_EXISTS: felt252 = 'REQUEST_EXISTS';
    const ERR_REQUEST_MISSING: felt252 = 'REQUEST_MISSING';

    #[derive(Copy, Drop, starknet::Store)]
    struct ValidationRecord {
        validator: ContractAddress,
        agent_id: u256,
        response: u8,
        response_hash: u256,
        tag: felt252,
        last_update: u64,
        exists: bool,
    }

    #[storage]
    pub struct Storage {
        identity_registry: ContractAddress,
        validations: Map<u256, ValidationRecord>,
        agent_request_count: Map<u256, u64>,
        agent_request_index: Map<(u256, u64), u256>,
        validator_request_count: Map<ContractAddress, u64>,
        validator_request_index: Map<(ContractAddress, u64), u256>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        ValidationRequest: ValidationRequest,
        ValidationResponse: ValidationResponse,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ValidationRequest {
        #[key]
        validator_address: ContractAddress,
        #[key]
        agent_id: u256,
        #[key]
        request_hash: u256,
        request_uri: felt252,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ValidationResponse {
        #[key]
        validator_address: ContractAddress,
        #[key]
        agent_id: u256,
        #[key]
        request_hash: u256,
        response: u8,
        response_uri: felt252,
        response_hash: u256,
        tag: felt252,
    }

    #[constructor]
    fn constructor(ref self: ContractState, identity_registry: ContractAddress) {
        self.identity_registry.write(identity_registry);
    }

    #[abi(embed_v0)]
    pub impl ValidationRegistryImpl of IValidationRegistry<ContractState> {
        fn validation_request(
            ref self: ContractState,
            validator_address: ContractAddress,
            agent_id: u256,
            request_uri: felt252,
            request_hash: u256
        ) {
            let caller = get_caller_address();
            let identity_registry = self.identity_registry.read();
            let identity = IIdentityRegistryDispatcher { contract_address: identity_registry };
            let is_operator = identity.is_agent_operator(agent_id, caller);
            assert(is_operator, ERR_NOT_OPERATOR);

            let record = self.validations.read(request_hash);
            assert(!record.exists, ERR_REQUEST_EXISTS);

            let stored = ValidationRecord {
                validator: validator_address,
                agent_id,
                response: 0,
                response_hash: u256 { low: 0, high: 0 },
                tag: 0,
                last_update: 0,
                exists: true,
            };
            self.validations.write(request_hash, stored);

            let agent_count = self.agent_request_count.read(agent_id) + 1;
            self.agent_request_count.write(agent_id, agent_count);
            self.agent_request_index.write((agent_id, agent_count), request_hash);

            let validator_count = self.validator_request_count.read(validator_address) + 1;
            self.validator_request_count.write(validator_address, validator_count);
            self.validator_request_index.write((validator_address, validator_count), request_hash);

            self.emit(Event::ValidationRequest(ValidationRequest {
                validator_address,
                agent_id,
                request_hash,
                request_uri,
            }));
        }

        fn validation_response(
            ref self: ContractState,
            request_hash: u256,
            response: u8,
            response_uri: felt252,
            response_hash: u256,
            tag: felt252
        ) {
            let mut record = self.validations.read(request_hash);
            assert(record.exists, ERR_REQUEST_MISSING);
            let caller = get_caller_address();
            assert(record.validator == caller, ERR_NOT_VALIDATOR);

            record.response = response;
            record.response_hash = response_hash;
            record.tag = tag;
            record.last_update = get_block_timestamp();
            self.validations.write(request_hash, record);

            self.emit(Event::ValidationResponse(ValidationResponse {
                validator_address: record.validator,
                agent_id: record.agent_id,
                request_hash,
                response,
                response_uri,
                response_hash,
                tag,
            }));
        }

        fn get_validation_status(
            self: @ContractState,
            request_hash: u256
        ) -> (ContractAddress, u256, u8, u256, felt252, u64) {
            let record = self.validations.read(request_hash);
            (record.validator, record.agent_id, record.response, record.response_hash, record.tag, record.last_update)
        }

        fn get_summary(
            self: @ContractState,
            agent_id: u256,
            validator_addresses: Array<ContractAddress>,
            tag: felt252
        ) -> (u64, u8) {
            if validator_addresses.len() == 0 {
                return (0, 0);
            }

            let total = self.agent_request_count.read(agent_id);
            let mut count: u64 = 0;
            let mut sum: u64 = 0;

            let mut idx: u64 = 1;
            while idx <= total {
                let request_hash = self.agent_request_index.read((agent_id, idx));
                let record = self.validations.read(request_hash);
                if tag != 0 && record.tag != tag {
                    idx += 1;
                    continue;
                }
                let validators = validator_addresses.span();
                if !contains_address(validators, record.validator) {
                    idx += 1;
                    continue;
                }
                sum += record.response.into();
                count += 1;
                idx += 1;
            }

            if count == 0 {
                return (0, 0);
            }
            let avg_u64 = sum / count;
            let avg: u8 = avg_u64.try_into().unwrap();
            (count, avg)
        }

        fn get_agent_validations(self: @ContractState, agent_id: u256) -> Array<u256> {
            let total = self.agent_request_count.read(agent_id);
            let mut requests = array![];
            let mut idx: u64 = 1;
            while idx <= total {
                requests.append(self.agent_request_index.read((agent_id, idx)));
                idx += 1;
            }
            requests
        }

        fn get_validator_requests(self: @ContractState, validator_address: ContractAddress) -> Array<u256> {
            let total = self.validator_request_count.read(validator_address);
            let mut requests = array![];
            let mut idx: u64 = 1;
            while idx <= total {
                requests.append(self.validator_request_index.read((validator_address, idx)));
                idx += 1;
            }
            requests
        }

        fn get_identity_registry(self: @ContractState) -> ContractAddress {
            self.identity_registry.read()
        }
    }

    fn contains_address(addresses: Span<ContractAddress>, target: ContractAddress) -> bool {
        let mut i: u32 = 0;
        let total = addresses.len();
        while i < total {
            if *addresses.at(i) == target {
                return true;
            }
            i += 1;
        }
        false
    }
}
