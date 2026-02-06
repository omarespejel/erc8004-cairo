use starknet::ContractAddress;

#[starknet::interface]
pub trait IReputationRegistry<TContractState> {
    fn give_feedback(
        ref self: TContractState,
        agent_id: u256,
        value: i128,
        value_decimals: u8,
        tag1: felt252,
        tag2: felt252,
        endpoint: felt252,
        feedback_uri: felt252,
        feedback_hash: u256
    );
    fn revoke_feedback(ref self: TContractState, agent_id: u256, feedback_index: u64);
    fn append_response(
        ref self: TContractState,
        agent_id: u256,
        client_address: ContractAddress,
        feedback_index: u64,
        response_uri: felt252,
        response_hash: u256
    );
    fn read_feedback(
        self: @TContractState,
        agent_id: u256,
        client_address: ContractAddress,
        feedback_index: u64
    ) -> (i128, u8, felt252, felt252, bool);
    fn read_all_feedback(
        self: @TContractState,
        agent_id: u256,
        client_addresses: Array<ContractAddress>,
        tag1: felt252,
        tag2: felt252,
        include_revoked: bool
    ) -> (Array<ContractAddress>, Array<u64>, Array<i128>, Array<u8>, Array<felt252>, Array<felt252>, Array<bool>);
    fn read_feedback_page(
        self: @TContractState,
        agent_id: u256,
        client_address: ContractAddress,
        start_index: u64,
        limit: u64
    ) -> (Array<i128>, Array<u8>, Array<felt252>, Array<felt252>, Array<bool>);
    fn get_last_index(
        self: @TContractState,
        agent_id: u256,
        client_address: ContractAddress
    ) -> u64;
    fn get_summary(
        self: @TContractState,
        agent_id: u256,
        client_addresses: Array<ContractAddress>,
        tag1: felt252,
        tag2: felt252
    ) -> (u64, i128, u8);
    fn get_clients_page(
        self: @TContractState,
        agent_id: u256,
        start_index: u64,
        limit: u64
    ) -> Array<ContractAddress>;
    fn get_clients(self: @TContractState, agent_id: u256) -> Array<ContractAddress>;
    fn get_response_count(
        self: @TContractState,
        agent_id: u256,
        client_address: ContractAddress,
        feedback_index: u64,
        responders: Array<ContractAddress>
    ) -> u64;
    fn get_identity_registry(self: @TContractState) -> ContractAddress;
}

#[starknet::contract]
pub mod ReputationRegistry {
    use core::array::ArrayTrait;
    use core::traits::TryInto;
    use starknet::get_caller_address;
    use starknet::storage::*;
    use starknet::ContractAddress;
    use super::IReputationRegistry;
    use super::super::identity_registry::{
        IIdentityRegistryDispatcher, IIdentityRegistryDispatcherTrait,
    };

    const ERR_AGENT_OPERATOR: felt252 = 'AGENT_OPERATOR';
    const ERR_INVALID_DECIMALS: felt252 = 'INVALID_DECIMALS';
    const ERR_INVALID_INDEX: felt252 = 'INVALID_INDEX';

    #[derive(Copy, Drop, starknet::Store)]
    struct FeedbackRecord {
        value: i128,
        value_decimals: u8,
        tag1: felt252,
        tag2: felt252,
        is_revoked: bool,
    }

    #[storage]
    pub struct Storage {
        identity_registry: ContractAddress,
        feedback_counts: Map<(u256, ContractAddress), u64>,
        feedbacks: Map<(u256, ContractAddress, u64), FeedbackRecord>,
        agent_clients: Map<(u256, ContractAddress), bool>,
        agent_client_count: Map<u256, u64>,
        agent_client_index: Map<(u256, u64), ContractAddress>,
        response_counts: Map<(u256, ContractAddress, u64), u64>,
        response_counts_by_responder: Map<(u256, ContractAddress, u64, ContractAddress), u64>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        NewFeedback: NewFeedback,
        FeedbackRevoked: FeedbackRevoked,
        ResponseAppended: ResponseAppended,
    }

    #[derive(Drop, starknet::Event)]
    pub struct NewFeedback {
        #[key]
        agent_id: u256,
        #[key]
        client_address: ContractAddress,
        #[key]
        feedback_index: u64,
        value: i128,
        value_decimals: u8,
        tag1: felt252,
        tag2: felt252,
        endpoint: felt252,
        feedback_uri: felt252,
        feedback_hash: u256,
    }

    #[derive(Drop, starknet::Event)]
    pub struct FeedbackRevoked {
        #[key]
        agent_id: u256,
        #[key]
        client_address: ContractAddress,
        #[key]
        feedback_index: u64,
    }

    #[derive(Drop, starknet::Event)]
    pub struct ResponseAppended {
        #[key]
        agent_id: u256,
        #[key]
        client_address: ContractAddress,
        #[key]
        feedback_index: u64,
        #[key]
        responder: ContractAddress,
        response_uri: felt252,
        response_hash: u256,
    }

    #[constructor]
    fn constructor(ref self: ContractState, identity_registry: ContractAddress) {
        self.identity_registry.write(identity_registry);
    }

    #[abi(embed_v0)]
    pub impl ReputationRegistryImpl of IReputationRegistry<ContractState> {
        fn give_feedback(
            ref self: ContractState,
            agent_id: u256,
            value: i128,
            value_decimals: u8,
            tag1: felt252,
            tag2: felt252,
            endpoint: felt252,
            feedback_uri: felt252,
            feedback_hash: u256
        ) {
            assert(value_decimals <= 18, ERR_INVALID_DECIMALS);
            let caller = get_caller_address();
            let identity_registry = self.identity_registry.read();
            let identity = IIdentityRegistryDispatcher { contract_address: identity_registry };
            let is_operator = identity.is_agent_operator(agent_id, caller);
            assert(!is_operator, ERR_AGENT_OPERATOR);

            let current_index = self.feedback_counts.read((agent_id, caller));
            let next_index = current_index + 1;
            self.feedback_counts.write((agent_id, caller), next_index);

            let record = FeedbackRecord {
                value,
                value_decimals,
                tag1,
                tag2,
                is_revoked: false,
            };
            self.feedbacks.write((agent_id, caller, next_index), record);

            let known_client = self.agent_clients.read((agent_id, caller));
            if !known_client {
                let count = self.agent_client_count.read(agent_id);
                let next_count = count + 1;
                self.agent_client_count.write(agent_id, next_count);
                self.agent_client_index.write((agent_id, next_count), caller);
                self.agent_clients.write((agent_id, caller), true);
            }

            self.emit(Event::NewFeedback(NewFeedback {
                agent_id,
                client_address: caller,
                feedback_index: next_index,
                value,
                value_decimals,
                tag1,
                tag2,
                endpoint,
                feedback_uri,
                feedback_hash,
            }));
        }

        fn revoke_feedback(ref self: ContractState, agent_id: u256, feedback_index: u64) {
            let caller = get_caller_address();
            let last_index = self.feedback_counts.read((agent_id, caller));
            assert(feedback_index > 0 && feedback_index <= last_index, ERR_INVALID_INDEX);
            let record = self.feedbacks.read((agent_id, caller, feedback_index));
            let updated = FeedbackRecord {
                value: record.value,
                value_decimals: record.value_decimals,
                tag1: record.tag1,
                tag2: record.tag2,
                is_revoked: true,
            };
            self.feedbacks.write((agent_id, caller, feedback_index), updated);
            self.emit(Event::FeedbackRevoked(FeedbackRevoked {
                agent_id,
                client_address: caller,
                feedback_index,
            }));
        }

        fn append_response(
            ref self: ContractState,
            agent_id: u256,
            client_address: ContractAddress,
            feedback_index: u64,
            response_uri: felt252,
            response_hash: u256
        ) {
            let last_index = self.feedback_counts.read((agent_id, client_address));
            assert(feedback_index > 0 && feedback_index <= last_index, ERR_INVALID_INDEX);
            let responder = get_caller_address();
            let total_key = (agent_id, client_address, feedback_index);
            let total = self.response_counts.read(total_key);
            self.response_counts.write(total_key, total + 1);
            let responder_key = (agent_id, client_address, feedback_index, responder);
            let responder_count = self.response_counts_by_responder.read(responder_key);
            self.response_counts_by_responder.write(responder_key, responder_count + 1);

            self.emit(Event::ResponseAppended(ResponseAppended {
                agent_id,
                client_address,
                feedback_index,
                responder,
                response_uri,
                response_hash,
            }));
        }

        fn read_feedback(
            self: @ContractState,
            agent_id: u256,
            client_address: ContractAddress,
            feedback_index: u64
        ) -> (i128, u8, felt252, felt252, bool) {
            let record = self.feedbacks.read((agent_id, client_address, feedback_index));
            (record.value, record.value_decimals, record.tag1, record.tag2, record.is_revoked)
        }

        fn read_all_feedback(
            self: @ContractState,
            agent_id: u256,
            client_addresses: Array<ContractAddress>,
            tag1: felt252,
            tag2: felt252,
            include_revoked: bool
        ) -> (Array<ContractAddress>, Array<u64>, Array<i128>, Array<u8>, Array<felt252>, Array<felt252>, Array<bool>) {
            let mut clients = array![];
            let mut feedback_indexes = array![];
            let mut values = array![];
            let mut decimals = array![];
            let mut tag1s = array![];
            let mut tag2s = array![];
            let mut revoked = array![];

            let mut i: u32 = 0;
            let total_clients = client_addresses.len();
            while i < total_clients {
                let client = *client_addresses.at(i);
                let last_index = self.feedback_counts.read((agent_id, client));
                let mut idx: u64 = 1;
                while idx <= last_index {
                    let record = self.feedbacks.read((agent_id, client, idx));
                    if !include_revoked && record.is_revoked {
                        idx += 1;
                        continue;
                    }
                    if tag1 != 0 && record.tag1 != tag1 {
                        idx += 1;
                        continue;
                    }
                    if tag2 != 0 && record.tag2 != tag2 {
                        idx += 1;
                        continue;
                    }

                    clients.append(client);
                    feedback_indexes.append(idx);
                    values.append(record.value);
                    decimals.append(record.value_decimals);
                    tag1s.append(record.tag1);
                    tag2s.append(record.tag2);
                    revoked.append(record.is_revoked);
                    idx += 1;
                }
                i += 1;
            }

            (clients, feedback_indexes, values, decimals, tag1s, tag2s, revoked)
        }

        fn read_feedback_page(
            self: @ContractState,
            agent_id: u256,
            client_address: ContractAddress,
            start_index: u64,
            limit: u64
        ) -> (Array<i128>, Array<u8>, Array<felt252>, Array<felt252>, Array<bool>) {
            let mut values = array![];
            let mut decimals = array![];
            let mut tag1s = array![];
            let mut tag2s = array![];
            let mut revoked = array![];
            if limit == 0 {
                return (values, decimals, tag1s, tag2s, revoked);
            }

            let last_index = self.feedback_counts.read((agent_id, client_address));
            let mut idx = start_index;
            if idx == 0 {
                idx = 1;
            }
            let mut read_count: u64 = 0;
            while idx <= last_index && read_count < limit {
                let record = self.feedbacks.read((agent_id, client_address, idx));
                values.append(record.value);
                decimals.append(record.value_decimals);
                tag1s.append(record.tag1);
                tag2s.append(record.tag2);
                revoked.append(record.is_revoked);
                idx += 1;
                read_count += 1;
            }

            (values, decimals, tag1s, tag2s, revoked)
        }

        fn get_last_index(
            self: @ContractState,
            agent_id: u256,
            client_address: ContractAddress
        ) -> u64 {
            self.feedback_counts.read((agent_id, client_address))
        }

        fn get_summary(
            self: @ContractState,
            agent_id: u256,
            client_addresses: Array<ContractAddress>,
            tag1: felt252,
            tag2: felt252
        ) -> (u64, i128, u8) {
            let total_clients = client_addresses.len();
            if total_clients == 0 {
                return (0, 0, 0);
            }

            let mut count: u64 = 0;
            let mut sum: i128 = 0;
            let mut summary_decimals: u8 = 0;

            let mut i: u32 = 0;
            while i < total_clients {
                let client = *client_addresses.at(i);
                let last_index = self.feedback_counts.read((agent_id, client));
                let mut idx: u64 = 1;
                while idx <= last_index {
                    let record = self.feedbacks.read((agent_id, client, idx));
                    if record.is_revoked {
                        idx += 1;
                        continue;
                    }
                    if tag1 != 0 && record.tag1 != tag1 {
                        idx += 1;
                        continue;
                    }
                    if tag2 != 0 && record.tag2 != tag2 {
                        idx += 1;
                        continue;
                    }

                    let value = record.value;
                    let decimals = record.value_decimals;
                    let mut scaled_value = value;
                    if decimals > summary_decimals {
                        let diff = decimals - summary_decimals;
                        let scale = pow10_i128(diff);
                        sum = sum * scale;
                        summary_decimals = decimals;
                    } else if decimals < summary_decimals {
                        let diff = summary_decimals - decimals;
                        let scale = pow10_i128(diff);
                        scaled_value = value * scale;
                    }

                    sum += scaled_value;
                    count += 1;
                    idx += 1;
                }
                i += 1;
            }

            if count == 0 {
                return (0, 0, 0);
            }
            let count_i128: i128 = count.try_into().unwrap();
            let average = sum / count_i128;
            (count, average, summary_decimals)
        }

        fn get_clients_page(
            self: @ContractState,
            agent_id: u256,
            start_index: u64,
            limit: u64
        ) -> Array<ContractAddress> {
            let mut clients = array![];
            if limit == 0 {
                return clients;
            }

            let total = self.agent_client_count.read(agent_id);
            let mut idx = start_index;
            if idx == 0 {
                idx = 1;
            }
            let mut read_count: u64 = 0;
            while idx <= total && read_count < limit {
                let client = self.agent_client_index.read((agent_id, idx));
                clients.append(client);
                idx += 1;
                read_count += 1;
            }
            clients
        }

        fn get_clients(self: @ContractState, agent_id: u256) -> Array<ContractAddress> {
            let total = self.agent_client_count.read(agent_id);
            self.get_clients_page(agent_id, 1, total)
        }

        fn get_response_count(
            self: @ContractState,
            agent_id: u256,
            client_address: ContractAddress,
            feedback_index: u64,
            responders: Array<ContractAddress>
        ) -> u64 {
            let total_key = (agent_id, client_address, feedback_index);
            if responders.len() == 0 {
                return self.response_counts.read(total_key);
            }

            let mut count: u64 = 0;
            let mut i: u32 = 0;
            let total = responders.len();
            while i < total {
                let responder = *responders.at(i);
                let key = (agent_id, client_address, feedback_index, responder);
                count += self.response_counts_by_responder.read(key);
                i += 1;
            }
            count
        }

        fn get_identity_registry(self: @ContractState) -> ContractAddress {
            self.identity_registry.read()
        }
    }

    fn pow10_i128(exp: u8) -> i128 {
        let mut result: i128 = 1;
        let mut i: u8 = 0;
        while i < exp {
            result = result * 10;
            i += 1;
        }
        result
    }
}
