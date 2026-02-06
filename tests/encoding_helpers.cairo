use core::array::ArrayTrait;
use snforge_std::{declare, DeclareResultTrait, ContractClassTrait};

use erc8004_starknet::encoding_helpers::{
    IEncodingHelpersDispatcher, IEncodingHelpersDispatcherTrait,
};

fn deploy_helpers() -> IEncodingHelpersDispatcher {
    let contract = declare("EncodingHelpers");
    let constructor_args = array![];
    let (contract_address, _err) = contract.unwrap().contract_class().deploy(@constructor_args).unwrap();
    IEncodingHelpersDispatcher { contract_address }
}

#[test]
fn test_keccak_helpers_deterministic() {
    let helpers = deploy_helpers();
    let mut input = array![];
    input.append(u256 { low: 1, high: 0 });
    input.append(u256 { low: 2, high: 0 });

    let hash1 = helpers.keccak_u256s_be(input.clone());
    let hash2 = helpers.keccak_u256s_be(input.clone());
    assert(hash1.low == hash2.low && hash1.high == hash2.high, 'HASH_EQ');

    let mut input2 = array![];
    input2.append(u256 { low: 3, high: 0 });
    let hash3 = helpers.keccak_u256s_be(input2);
    assert(hash1.low != hash3.low || hash1.high != hash3.high, 'HASH_DIFF');
}

#[test]
fn test_starknet_keccak_masking() {
    let helpers = deploy_helpers();
    let mut input = array![];
    input.append(u256 { low: 1, high: 0 });
    input.append(u256 { low: 2, high: 0 });

    let keccak = helpers.keccak_u256s_be(input.clone());
    let starknet_hash = helpers.starknet_keccak_u256s_be(input);

    let mask_high: u128 = (1_u128 << 122) - 1_u128;
    let masked_high = keccak.high & mask_high;
    let high: felt252 = masked_high.into();
    let low: felt252 = keccak.low.into();
    let expected = (high << 128) + low;
    assert(starknet_hash == expected, 'SN_KECCAK');
}
