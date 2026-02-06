#[starknet::interface]
pub trait IEncodingHelpers<TContractState> {
    fn keccak_u256s_be(self: @TContractState, input: Array<u256>) -> u256;
    fn keccak_u256s_le(self: @TContractState, input: Array<u256>) -> u256;
    fn starknet_keccak_u256s_be(self: @TContractState, input: Array<u256>) -> felt252;
    fn starknet_keccak_u256s_le(self: @TContractState, input: Array<u256>) -> felt252;
}

#[starknet::contract]
pub mod EncodingHelpers {
    use core::array::{ArrayTrait, Span, SpanTrait};
    use core::integer;
    use core::option::OptionTrait;
    use core::traits::TryInto;
    use starknet::SyscallResultTrait;
    use super::IEncodingHelpers;

    const KECCAK_FULL_RATE_IN_U64S: usize = 17;

    #[storage]
    pub struct Storage {}

    #[abi(embed_v0)]
    pub impl EncodingHelpersImpl of IEncodingHelpers<ContractState> {
        fn keccak_u256s_be(self: @ContractState, input: Array<u256>) -> u256 {
            keccak_u256s_be_inputs(input.span())
        }

        fn keccak_u256s_le(self: @ContractState, input: Array<u256>) -> u256 {
            keccak_u256s_le_inputs(input.span())
        }

        fn starknet_keccak_u256s_be(self: @ContractState, input: Array<u256>) -> felt252 {
            let hash = keccak_u256s_be_inputs(input.span());
            let masked = mask_u256_250(hash);
            u256_to_felt(masked)
        }

        fn starknet_keccak_u256s_le(self: @ContractState, input: Array<u256>) -> felt252 {
            let hash = keccak_u256s_le_inputs(input.span());
            let masked = mask_u256_250(hash);
            u256_to_felt(masked)
        }
    }

    fn u128_to_u64(input: u128) -> u64 {
        input.try_into().unwrap()
    }

    fn u128_split(input: u128) -> (u64, u64) {
        let (high, low) = integer::u128_safe_divmod(
            input, 0x10000000000000000_u128.try_into().unwrap()
        );
        (u128_to_u64(high), u128_to_u64(low))
    }

    fn keccak_add_u256_le(ref keccak_input: Array::<u64>, v: u256) {
        let (high, low) = u128_split(v.low);
        keccak_input.append(low);
        keccak_input.append(high);
        let (high, low) = u128_split(v.high);
        keccak_input.append(low);
        keccak_input.append(high);
    }

    fn keccak_add_u256_be(ref keccak_input: Array::<u64>, v: u256) {
        let (high, low) = u128_split(integer::u128_byte_reverse(v.high));
        keccak_input.append(low);
        keccak_input.append(high);
        let (high, low) = u128_split(integer::u128_byte_reverse(v.low));
        keccak_input.append(low);
        keccak_input.append(high);
    }

    fn keccak_u256s_le_inputs(mut input: Span<u256>) -> u256 {
        let mut keccak_input: Array::<u64> = Default::default();
        loop {
            match input.pop_front() {
                Option::Some(v) => {
                    keccak_add_u256_le(ref keccak_input, *v);
                },
                Option::None(_) => { break (); },
            };
        };
        add_padding(ref keccak_input);
        starknet::syscalls::keccak_syscall(keccak_input.span()).unwrap_syscall()
    }

    fn keccak_u256s_be_inputs(mut input: Span<u256>) -> u256 {
        let mut keccak_input: Array::<u64> = Default::default();
        loop {
            match input.pop_front() {
                Option::Some(v) => {
                    keccak_add_u256_be(ref keccak_input, *v);
                },
                Option::None(_) => { break (); },
            };
        };
        add_padding(ref keccak_input);
        starknet::syscalls::keccak_syscall(keccak_input.span()).unwrap_syscall()
    }

    fn add_padding(ref input: Array<u64>) {
        let divisor = KECCAK_FULL_RATE_IN_U64S.try_into().unwrap();
        let (_q, r) = integer::u32_safe_divmod(input.len(), divisor);
        let padding_len = KECCAK_FULL_RATE_IN_U64S - r;
        if padding_len == 1 {
            input.append(0x8000000000000001);
            return ();
        }
        input.append(1);
        finalize_padding(ref input, padding_len - 1);
    }

    fn finalize_padding(ref input: Array<u64>, padding_len: u32) {
        if padding_len == 1 {
            input.append(0x8000000000000000);
            return ();
        }
        input.append(0);
        finalize_padding(ref input, padding_len - 1);
    }

    fn mask_u256_250(value: u256) -> u256 {
        let mask_high: u128 = (1_u128 << 122) - 1_u128;
        let masked_high = value.high & mask_high;
        u256 { low: value.low, high: masked_high }
    }

    fn u256_to_felt(value: u256) -> felt252 {
        let high: felt252 = value.high.into();
        let low: felt252 = value.low.into();
        (high << 128) + low
    }
}
