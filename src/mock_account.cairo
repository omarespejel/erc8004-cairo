#[starknet::contract]
pub mod MockAccount {
    use starknet::storage::*;

    #[storage]
    pub struct Storage {
        valid: bool,
    }

    #[constructor]
    fn constructor(ref self: ContractState, valid: bool) {
        self.valid.write(valid);
    }

    #[external(v0)]
    fn is_valid_signature(self: @ContractState, _hash: felt252, _signature: Array<felt252>) -> felt252 {
        if self.valid.read() {
            starknet::VALIDATED
        } else {
            0
        }
    }
}
