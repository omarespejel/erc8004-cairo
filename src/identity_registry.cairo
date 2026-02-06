use core::byte_array::ByteArray;
use core::num::traits::Zero;
use openzeppelin::interfaces::accounts::{ISRC6Dispatcher, ISRC6DispatcherTrait};
use openzeppelin::introspection::src5::SRC5Component;
use openzeppelin::token::erc721::ERC721Component;
use openzeppelin::utils::snip12::{OffchainMessageHash, SNIP12Metadata, StructHash};
use starknet::ContractAddress;

#[derive(Copy, Drop, Serde)]
pub struct MetadataEntry {
    pub metadata_key: felt252,
    pub metadata_value: felt252,
}

#[derive(Clone, Drop, Serde)]
pub struct MetadataBytesEntry {
    pub metadata_key: felt252,
    pub metadata_value: ByteArray,
}

#[starknet::interface]
pub trait IIdentityRegistry<TContractState> {
    fn register(ref self: TContractState, agent_uri: ByteArray) -> u256;
    fn register_empty(ref self: TContractState) -> u256;
    fn register_with_hash(ref self: TContractState, agent_uri: ByteArray, agent_uri_hash: u256) -> u256;
    fn register_with_metadata(ref self: TContractState, agent_uri: ByteArray, metadata: Array<MetadataEntry>) -> u256;
    fn register_with_metadata_bytes(
        ref self: TContractState,
        agent_uri: ByteArray,
        metadata: Array<MetadataBytesEntry>
    ) -> u256;
    fn set_agent_uri(ref self: TContractState, agent_id: u256, new_uri: ByteArray);
    fn get_agent_uri(self: @TContractState, agent_id: u256) -> ByteArray;
    fn set_agent_uri_hash(ref self: TContractState, agent_id: u256, agent_uri_hash: u256);
    fn get_agent_uri_hash(self: @TContractState, agent_id: u256) -> u256;
    fn set_agent_wallet(
        ref self: TContractState,
        agent_id: u256,
        new_wallet: ContractAddress,
        nonce: u128,
        deadline: u64,
        signature: Array<felt252>
    );
    fn get_agent_wallet(self: @TContractState, agent_id: u256) -> ContractAddress;
    fn unset_agent_wallet(ref self: TContractState, agent_id: u256);
    fn get_agent_wallet_nonce(self: @TContractState, agent_id: u256) -> u128;
    fn set_metadata(ref self: TContractState, agent_id: u256, metadata_key: felt252, metadata_value: felt252);
    fn get_metadata(self: @TContractState, agent_id: u256, metadata_key: felt252) -> felt252;
    fn set_metadata_bytes(ref self: TContractState, agent_id: u256, metadata_key: felt252, metadata_value: ByteArray);
    fn get_metadata_bytes(self: @TContractState, agent_id: u256, metadata_key: felt252) -> ByteArray;
    fn is_agent_operator(self: @TContractState, agent_id: u256, operator: ContractAddress) -> bool;
    fn exists(self: @TContractState, agent_id: u256) -> bool;
}

#[starknet::contract]
pub mod IdentityRegistry {
    use core::byte_array::ByteArray;
    use core::hash::{HashStateExTrait, HashStateTrait};
    use core::poseidon::PoseidonTrait;
    use core::traits::Into;
    use starknet::{get_block_timestamp, get_caller_address};
    use starknet::storage::*;
    use starknet::ContractAddress;
    use super::{
        ERC721Component,
        IIdentityRegistry,
        ISRC6Dispatcher,
        ISRC6DispatcherTrait,
        MetadataBytesEntry,
        MetadataEntry,
    };
    use super::{OffchainMessageHash, SNIP12Metadata, StructHash};
    use super::SRC5Component;
    use super::Zero;

    const ERR_NOT_AUTHORIZED: felt252 = 'NOT_AUTHORIZED';
    const ERR_INVALID_NONCE: felt252 = 'INVALID_NONCE';
    const ERR_DEADLINE_EXPIRED: felt252 = 'DEADLINE_EXPIRED';
    const ERR_INVALID_SIGNATURE: felt252 = 'INVALID_SIGNATURE';
    const ERR_RESERVED_METADATA_KEY: felt252 = 'RESERVED_KEY';
    const AGENT_WALLET_KEY: felt252 = 'agentWallet';

    const MESSAGE_TYPE_HASH: felt252 = selector!(
        "\"SetAgentWallet\"(\"agentId\":\"u256\",\"newWallet\":\"ContractAddress\",\"nonce\":\"u128\",\"deadline\":\"timestamp\")\"u256\"(\"low\":\"u128\",\"high\":\"u128\")"
    );

    #[derive(Copy, Drop, Hash)]
    struct SetAgentWalletMessage {
        agent_id: u256,
        new_wallet: ContractAddress,
        nonce: u128,
        deadline: u128,
    }

    impl SetAgentWalletStructHashImpl of StructHash<SetAgentWalletMessage> {
        fn hash_struct(self: @SetAgentWalletMessage) -> felt252 {
            let hash_state = PoseidonTrait::new();
            hash_state.update_with(MESSAGE_TYPE_HASH).update_with(*self).finalize()
        }
    }

    impl IdentityRegistryMetadataImpl of SNIP12Metadata {
        fn name() -> felt252 {
            'StarknetAgentRegistry'
        }

        fn version() -> felt252 {
            '1'
        }
    }

    #[storage]
    pub struct Storage {
        #[substorage(v0)]
        erc721: ERC721Component::Storage,
        #[substorage(v0)]
        src5: SRC5Component::Storage,
        next_agent_id: u256,
        agent_uris: Map<u256, ByteArray>,
        agent_uri_hashes: Map<u256, u256>,
        agent_wallets: Map<u256, ContractAddress>,
        agent_wallet_nonces: Map<u256, u128>,
        metadata: Map<(u256, felt252), felt252>,
        metadata_bytes: Map<(u256, felt252), ByteArray>,
    }

    #[event]
    #[derive(Drop, starknet::Event)]
    pub enum Event {
        #[flat]
        ERC721Event: ERC721Component::Event,
        #[flat]
        SRC5Event: SRC5Component::Event,
        Registered: Registered,
        URIUpdated: URIUpdated,
        URIHashUpdated: URIHashUpdated,
        MetadataSet: MetadataSet,
        MetadataBytesSet: MetadataBytesSet,
        AgentWalletUpdated: AgentWalletUpdated,
        AgentWalletCleared: AgentWalletCleared,
    }

    #[derive(Drop, starknet::Event)]
    pub struct Registered {
        #[key]
        agent_id: u256,
        #[key]
        owner: ContractAddress,
        agent_uri: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct URIUpdated {
        #[key]
        agent_id: u256,
        updated_by: ContractAddress,
        agent_uri: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct URIHashUpdated {
        #[key]
        agent_id: u256,
        agent_uri_hash: u256,
    }

    #[derive(Drop, starknet::Event)]
    pub struct MetadataSet {
        #[key]
        agent_id: u256,
        #[key]
        metadata_key: felt252,
        metadata_value: felt252,
    }

    #[derive(Drop, starknet::Event)]
    pub struct MetadataBytesSet {
        #[key]
        agent_id: u256,
        #[key]
        metadata_key: felt252,
        metadata_value: ByteArray,
    }

    #[derive(Drop, starknet::Event)]
    pub struct AgentWalletUpdated {
        #[key]
        agent_id: u256,
        #[key]
        new_wallet: ContractAddress,
    }

    #[derive(Drop, starknet::Event)]
    pub struct AgentWalletCleared {
        #[key]
        agent_id: u256,
    }

    component!(path: ERC721Component, storage: erc721, event: ERC721Event);
    component!(path: SRC5Component, storage: src5, event: SRC5Event);

    #[abi(embed_v0)]
    pub impl ERC721MixinImpl = ERC721Component::ERC721MixinImpl<ContractState>;
    impl ERC721InternalImpl = ERC721Component::InternalImpl<ContractState>;

    impl SRC5InternalImpl = SRC5Component::InternalImpl<ContractState>;

    #[constructor]
    fn constructor(ref self: ContractState, name: ByteArray, symbol: ByteArray, base_uri: ByteArray) {
        self.erc721.initializer(name, symbol, base_uri);
        self.next_agent_id.write(u256 { low: 1, high: 0 });
    }

    #[abi(embed_v0)]
    pub impl IdentityRegistryImpl of IIdentityRegistry<ContractState> {
        fn register(ref self: ContractState, agent_uri: ByteArray) -> u256 {
            let zero_hash = u256 { low: 0, high: 0 };
            register_internal(ref self, agent_uri, zero_hash)
        }

        fn register_empty(ref self: ContractState) -> u256 {
            let zero_hash = u256 { low: 0, high: 0 };
            register_internal(ref self, "", zero_hash)
        }

        fn register_with_hash(ref self: ContractState, agent_uri: ByteArray, agent_uri_hash: u256) -> u256 {
            register_internal(ref self, agent_uri, agent_uri_hash)
        }

        fn register_with_metadata(
            ref self: ContractState,
            agent_uri: ByteArray,
            metadata: Array<MetadataEntry>
        ) -> u256 {
            let zero_hash = u256 { low: 0, high: 0 };
            let agent_id = register_internal(ref self, agent_uri, zero_hash);
            let mut i: u32 = 0;
            let total = metadata.len();
            while i < total {
                let entry = *metadata.at(i);
                set_metadata_internal(ref self, agent_id, entry.metadata_key, entry.metadata_value);
                i += 1;
            }
            agent_id
        }

        fn register_with_metadata_bytes(
            ref self: ContractState,
            agent_uri: ByteArray,
            metadata: Array<MetadataBytesEntry>
        ) -> u256 {
            let zero_hash = u256 { low: 0, high: 0 };
            let agent_id = register_internal(ref self, agent_uri, zero_hash);
            let mut i: u32 = 0;
            let total = metadata.len();
            while i < total {
                let entry = metadata.at(i);
                let key = *entry.metadata_key;
                let value = entry.metadata_value.clone();
                set_metadata_bytes_internal(ref self, agent_id, key, value);
                i += 1;
            }
            agent_id
        }

        fn set_agent_uri(ref self: ContractState, agent_id: u256, new_uri: ByteArray) {
            let caller = get_caller_address();
            assert_agent_operator(@self, agent_id, caller);
            self.agent_uris.write(agent_id, new_uri.clone());
            self.emit(Event::URIUpdated(URIUpdated { agent_id, updated_by: caller, agent_uri: new_uri }));
        }

        fn get_agent_uri(self: @ContractState, agent_id: u256) -> ByteArray {
            self.agent_uris.read(agent_id)
        }

        fn set_agent_uri_hash(ref self: ContractState, agent_id: u256, agent_uri_hash: u256) {
            let caller = get_caller_address();
            assert_agent_operator(@self, agent_id, caller);
            self.agent_uri_hashes.write(agent_id, agent_uri_hash);
            self.emit(Event::URIHashUpdated(URIHashUpdated { agent_id, agent_uri_hash }));
        }

        fn get_agent_uri_hash(self: @ContractState, agent_id: u256) -> u256 {
            self.agent_uri_hashes.read(agent_id)
        }

        fn set_agent_wallet(
            ref self: ContractState,
            agent_id: u256,
            new_wallet: ContractAddress,
            nonce: u128,
            deadline: u64,
            signature: Array<felt252>
        ) {
            let caller = get_caller_address();
            assert_agent_operator(@self, agent_id, caller);
            let current_nonce = self.agent_wallet_nonces.read(agent_id);
            assert(current_nonce == nonce, ERR_INVALID_NONCE);
            assert(get_block_timestamp() <= deadline, ERR_DEADLINE_EXPIRED);

            let message = SetAgentWalletMessage {
                agent_id,
                new_wallet,
                nonce,
                deadline: deadline.into(),
            };
            let message_hash = message.get_message_hash(new_wallet);
            let is_valid_signature =
                ISRC6Dispatcher { contract_address: new_wallet }.is_valid_signature(
                    message_hash, signature
                );
            let is_valid = is_valid_signature == starknet::VALIDATED || is_valid_signature == 1;
            assert(is_valid, ERR_INVALID_SIGNATURE);

            self.agent_wallets.write(agent_id, new_wallet);
            self.agent_wallet_nonces.write(agent_id, current_nonce + 1);
            self.emit(Event::AgentWalletUpdated(AgentWalletUpdated { agent_id, new_wallet }));
        }

        fn get_agent_wallet(self: @ContractState, agent_id: u256) -> ContractAddress {
            self.agent_wallets.read(agent_id)
        }

        fn unset_agent_wallet(ref self: ContractState, agent_id: u256) {
            let caller = get_caller_address();
            assert_agent_operator(@self, agent_id, caller);
            let zero: ContractAddress = Zero::zero();
            self.agent_wallets.write(agent_id, zero);
            self.emit(Event::AgentWalletCleared(AgentWalletCleared { agent_id }));
        }

        fn get_agent_wallet_nonce(self: @ContractState, agent_id: u256) -> u128 {
            self.agent_wallet_nonces.read(agent_id)
        }

        fn set_metadata(ref self: ContractState, agent_id: u256, metadata_key: felt252, metadata_value: felt252) {
            assert(metadata_key != AGENT_WALLET_KEY, ERR_RESERVED_METADATA_KEY);
            let caller = get_caller_address();
            assert_agent_operator(@self, agent_id, caller);
            set_metadata_internal(ref self, agent_id, metadata_key, metadata_value);
        }

        fn get_metadata(self: @ContractState, agent_id: u256, metadata_key: felt252) -> felt252 {
            self.metadata.read((agent_id, metadata_key))
        }

        fn set_metadata_bytes(
            ref self: ContractState,
            agent_id: u256,
            metadata_key: felt252,
            metadata_value: ByteArray
        ) {
            assert(metadata_key != AGENT_WALLET_KEY, ERR_RESERVED_METADATA_KEY);
            let caller = get_caller_address();
            assert_agent_operator(@self, agent_id, caller);
            set_metadata_bytes_internal(ref self, agent_id, metadata_key, metadata_value);
        }

        fn get_metadata_bytes(self: @ContractState, agent_id: u256, metadata_key: felt252) -> ByteArray {
            self.metadata_bytes.read((agent_id, metadata_key))
        }

        fn is_agent_operator(self: @ContractState, agent_id: u256, operator: ContractAddress) -> bool {
            let owner = self.erc721.owner_of(agent_id);
            if owner == operator {
                return true;
            }
            if self.erc721.is_approved_for_all(owner, operator) {
                return true;
            }
            self.erc721.get_approved(agent_id) == operator
        }

        fn exists(self: @ContractState, agent_id: u256) -> bool {
            self.erc721.exists(agent_id)
        }
    }

    fn assert_agent_operator(self: @ContractState, agent_id: u256, operator: ContractAddress) {
        let owner = self.erc721.owner_of(agent_id);
        let is_owner = owner == operator;
        let is_operator = self.erc721.is_approved_for_all(owner, operator);
        let is_approved = self.erc721.get_approved(agent_id) == operator;
        let allowed = is_owner || is_operator || is_approved;
        assert(allowed, ERR_NOT_AUTHORIZED);
    }

    fn register_internal(ref self: ContractState, agent_uri: ByteArray, agent_uri_hash: u256) -> u256 {
        let caller = get_caller_address();
        let agent_id = self.next_agent_id.read();
        let next_id = agent_id + u256 { low: 1, high: 0 };
        self.next_agent_id.write(next_id);

        self.erc721.mint(caller, agent_id);
        self.agent_uris.write(agent_id, agent_uri.clone());
        self.agent_uri_hashes.write(agent_id, agent_uri_hash);
        self.emit(Event::Registered(Registered { agent_id, owner: caller, agent_uri }));
        if !(agent_uri_hash.low == 0 && agent_uri_hash.high == 0) {
            self.emit(Event::URIHashUpdated(URIHashUpdated { agent_id, agent_uri_hash }));
        }
        agent_id
    }

    fn set_metadata_internal(
        ref self: ContractState,
        agent_id: u256,
        metadata_key: felt252,
        metadata_value: felt252
    ) {
        self.metadata.write((agent_id, metadata_key), metadata_value);
        self.emit(Event::MetadataSet(MetadataSet { agent_id, metadata_key, metadata_value }));
    }

    fn set_metadata_bytes_internal(
        ref self: ContractState,
        agent_id: u256,
        metadata_key: felt252,
        metadata_value: ByteArray
    ) {
        self.metadata_bytes.write((agent_id, metadata_key), metadata_value.clone());
        self.emit(Event::MetadataBytesSet(MetadataBytesSet {
            agent_id,
            metadata_key,
            metadata_value,
        }));
    }

    impl ERC721HooksImpl of ERC721Component::ERC721HooksTrait<ContractState> {
        fn before_update(
            ref self: ERC721Component::ComponentState<ContractState>,
            to: ContractAddress,
            token_id: u256,
            auth: ContractAddress,
        ) {
            let from = self.ERC721_owners.read(token_id);
            if !from.is_zero() && from != to {
                let mut state = unsafe_new_contract_state();
                let zero: ContractAddress = Zero::zero();
                state.agent_wallets.write(token_id, zero);
                state.agent_wallet_nonces.write(token_id, 0_u128);
                state.emit(Event::AgentWalletCleared(AgentWalletCleared { agent_id: token_id }));
            }
        }
    }

}
