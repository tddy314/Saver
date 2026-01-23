#[test_only]
module saver::saver_tests;
use std::unit_test;
use saver::saver::{Self, Config as SaverConfig, Vault as SaverReserve, Minter as SaverMinter, UserInfo as SaverUserInfo};
use saver::mock_adapter::{Self, AdapterConfig};
use saver::limiter::{Self, LimiterConfig};
use saver::mock::{Self, Vault as MockVault};
use saver::redeem_pool::{Self, Config as RdConfig};
use saver::yoct::{Self, YOCT};
use saver::sroct::{Self, SROCT};
use one::oct::{Self, OCT};
use one::test_scenario::{Self, Scenario};
use one::test_utils::{Self};
use one::coin::{Self, TreasuryCap, Coin};
use one::transfer::{Self};
use one::clock::{Self, Clock};
use std::debug::{Self, print};
use std::string::{Self, String};



const ENotImplemented: u64 = 0;
const AssignWrong: u64 = 1;

const Admin: address = @0xA;
const User1: address = @0xB;
const User2: address = @0xC;

const FIXED_POINT_SCALAR: u128 = 1000000000000000000;
const MAXIMUM_LIMIT: u128 = 1000000000000000000;
const MAX_DURATION: u128 = 85000;
const MIN_LIMIT: u128 = 0;
const PROTOCOL_FEE: u128 = 1000;
const MINIMUM_COLLATERLIZATION: u128 = 50;


fun init_redeem_pool(scenario: &mut Scenario) {
    test_scenario::next_tx(scenario, Admin);
    
    redeem_pool::test_init(test_scenario::ctx(scenario));
}

fun init_limiter(scenario: &mut Scenario) {
    test_scenario::next_tx(scenario, Admin);
    
    limiter::test_init(test_scenario::ctx(scenario));
}

fun init_saver(clock: &Clock, scenario: &mut Scenario){
    test_scenario::next_tx(scenario, Admin);

    // init saver config
    
    saver::test_init(test_scenario::ctx(scenario));

    // create minter for debt token
    test_scenario::next_tx(scenario, Admin);
    
    let limiter_config = test_scenario::take_shared<LimiterConfig>(scenario);
    let treasury_cap = test_scenario::take_from_address<TreasuryCap<SROCT>>(scenario, Admin);
    let saver_config = test_scenario::take_shared<SaverConfig>(scenario);
    saver::create_new_minter(
        treasury_cap,
        &saver_config,
        &limiter_config,
        clock,
        MAXIMUM_LIMIT,
        MIN_LIMIT,
        MAX_DURATION,
        PROTOCOL_FEE,
        Admin,
        MINIMUM_COLLATERLIZATION,
        test_scenario::ctx(scenario)
    );

    // create reserve
    test_scenario::next_tx(scenario, Admin);
    
    saver::init_vault_reserve<YOCT>(
        &saver_config,
        test_scenario::ctx(scenario)
    );

    // ceate vault
    test_scenario::next_tx(scenario, Admin);
    
    let mut yoct_minter = test_scenario::take_shared<SaverMinter<SROCT>>(scenario);
    saver::create_vault<OCT, SROCT>(
        &saver_config,
        clock,
        &mut yoct_minter,
        9,
        MAXIMUM_LIMIT,
        MAXIMUM_LIMIT,
        FIXED_POINT_SCALAR / 86400,
        test_scenario::ctx(scenario)
    );

    // return share object
    test_scenario::return_shared(saver_config);
    test_scenario::return_shared(limiter_config);
    test_scenario::return_shared(yoct_minter);

    test_scenario::next_tx(scenario, Admin);
}

fun init_adapter(clock: &Clock, scenario: &mut Scenario) {
    test_scenario::next_tx(scenario, Admin);

    // take all objects required
    let saver_config = test_scenario::take_shared<SaverConfig>(scenario);
    let limiter_config = test_scenario::take_shared<LimiterConfig>(scenario);

    // create adapter config
    test_scenario::next_tx(scenario, Admin);
    
    
    mock_adapter::create_adapter_config(&saver_config, test_scenario::ctx(scenario));

    test_scenario::next_tx(scenario, Admin);
    let adapter_config = test_scenario::take_shared<AdapterConfig>(scenario);

    // create U T S
    test_scenario::next_tx(scenario, Admin);
    
    mock_adapter::create_underlying_token_object<OCT, YOCT, SROCT>(
        &adapter_config,
        &limiter_config,
        9,
        9,
        MAXIMUM_LIMIT,
        MIN_LIMIT,
        MAX_DURATION,
        clock,
        test_scenario::ctx(scenario)
    );

    // create liquidate limiter
    test_scenario::next_tx(scenario, Admin);
    
    mock_adapter::create_liquidate_limiter<OCT, YOCT, SROCT>(
        &adapter_config,
        &limiter_config,
        MAXIMUM_LIMIT,
        MIN_LIMIT,
        MAX_DURATION,
        clock,
        test_scenario::ctx(scenario)
    );

    // return object
    test_scenario::return_shared(saver_config);
    test_scenario::return_shared(limiter_config);
    test_scenario::return_shared(adapter_config);

    test_scenario::next_tx(scenario, Admin);
}

fun init_shares_vault(_clock: &Clock, scenario: &mut Scenario) {
    test_scenario::next_tx(scenario, Admin);
    
    // create YOCT
    yoct::test_init(test_scenario::ctx(scenario));

    test_scenario::next_tx(scenario, Admin);
    let mut treasury_cap = test_scenario::take_from_sender<TreasuryCap<YOCT>>(scenario);

    {
        // for admin
        let yoct_coin = coin::mint(&mut treasury_cap, 10000000000000, test_scenario::ctx(scenario));
        transfer::public_transfer(yoct_coin, Admin);

        // for user
        let yoct_coin = coin::mint(&mut treasury_cap, 10000000000000, test_scenario::ctx(scenario));
        transfer::public_transfer(yoct_coin, User1);
    };

    test_scenario::next_tx(scenario, Admin);
    
    mock::create_vault<OCT, YOCT>(
        treasury_cap,
        test_scenario::ctx(scenario)
    );
}

fun create_sroct(_clock: &Clock, scenario: &mut Scenario) {
    test_scenario::next_tx(scenario, Admin);
    sroct::test_init( test_scenario::ctx(scenario));
}

fun prepare_state(clock: &Clock, scenario: &mut Scenario) {
    create_sroct(clock, scenario);
    init_shares_vault(clock, scenario);
    init_limiter(scenario);
    init_saver(clock, scenario);
    init_adapter(clock, scenario);
    init_redeem_pool(scenario);
}

fun init_saver_user_info<T, S>(minter: &SaverMinter<S>, scenario: &mut Scenario, sender: address) {
    test_scenario::next_tx(scenario, sender);
    saver::init_user_info<T, S>(minter, test_scenario::ctx(scenario));
    test_scenario::next_tx(scenario, sender);
}

#[test]
fun test_init() {
    // init clock and scenario
    let mut scenario = test_scenario::begin(Admin);
    let mut clock = clock::create_for_testing(test_scenario::ctx(&mut scenario));
    clock::set_for_testing(&mut clock, 1000);
    prepare_state(&clock, &mut scenario);

    // take all shared objects
    let saver_config = test_scenario::take_shared<SaverConfig>(&scenario);
    let limiter_config = test_scenario::take_shared<LimiterConfig>(&scenario);
    let adapter_config = test_scenario::take_shared<AdapterConfig>(&scenario);
    let mock_share_vault = test_scenario::take_shared<MockVault<OCT, YOCT>>(&scenario);
    let yoct_minter = test_scenario::take_shared<SaverMinter<SROCT>>(&scenario);

    // check saver info 
    let (saver_admin, saver_pending_admin) = saver::get_config(&saver_config);
    print(&saver_config);
    assert!(saver_admin == Admin, AssignWrong);
    assert!(saver_pending_admin == Admin, AssignWrong);
    
    // check share vault
    print(&mock_share_vault);

    // check yoct_minter
    print(&yoct_minter);

    // check admin balance
    let yoct_coin1 = test_scenario::take_from_address<Coin<YOCT>>(&scenario, Admin);
    print(&yoct_coin1);
    assert!(coin::value(&yoct_coin1) == 10000000000000, 0);

    let yoct_coin2 = test_scenario::take_from_address<Coin<YOCT>>(&scenario, User1);
    print(&yoct_coin2);
    assert!(coin::value(&yoct_coin2) == 10000000000000, 0);


    // return all shared objects 
    test_scenario::return_shared(saver_config);
    test_scenario::return_shared(limiter_config);
    test_scenario::return_shared(yoct_minter);
    test_scenario::return_shared(adapter_config);
    test_scenario::return_shared(mock_share_vault);
    test_scenario::return_to_address(Admin, yoct_coin1);
    test_scenario::return_to_address(User1, yoct_coin2);

    test_scenario::next_tx(&mut scenario, Admin);

    test_scenario::end(scenario);
    clock::destroy_for_testing(clock);
}

#[test]
public fun test_deposit() {
    // init clock and scenario
    let mut scenario = test_scenario::begin(Admin);
    let mut clock = clock::create_for_testing(test_scenario::ctx(&mut scenario));
    clock::set_for_testing(&mut clock, 1000);
    prepare_state(&clock, &mut scenario);

    // take all shared objects
    let mut saver_vault_reserve = test_scenario::take_shared<SaverReserve<YOCT>>(&scenario);
    let saver_config = test_scenario::take_shared<SaverConfig>(&scenario);
    let limiter_config = test_scenario::take_shared<LimiterConfig>(&scenario);
    let adapter_config = test_scenario::take_shared<AdapterConfig>(&scenario);
    let mut mock_share_vault = test_scenario::take_shared<MockVault<OCT, YOCT>>(&scenario);
    let mut sroct_minter = test_scenario::take_shared<SaverMinter<SROCT>>(&scenario);

    // init user1 info
    init_saver_user_info<YOCT, SROCT>(&sroct_minter, &mut scenario, User1);
    let mut user1_saver_info = test_scenario::take_from_address<SaverUserInfo<YOCT, SROCT>>(&scenario, User1);
    print(&user1_saver_info);

    // split coin
    
    test_scenario::next_tx(&mut scenario, User1);
    let amount_to_deposit: u64 = 10000000;
    let mut user1_yoct = test_scenario::take_from_address<Coin<YOCT>>(&scenario, User1);
    let yoct_to_deposit = coin::split(&mut user1_yoct, amount_to_deposit, test_scenario::ctx(&mut scenario));

    // deposit
    mock_adapter::deposit(
        &adapter_config,
        yoct_to_deposit,
        &mut user1_saver_info,
        &mut saver_vault_reserve,
        &mut sroct_minter,
        &clock,
        &mock_share_vault
    );

    test_scenario::next_tx(&mut scenario, User1);
    print(&user1_saver_info);

    // return all shared objects 
    test_scenario::return_shared(saver_config);
    test_scenario::return_shared(limiter_config);
    test_scenario::return_shared(sroct_minter);
    test_scenario::return_shared(adapter_config);
    test_scenario::return_shared(mock_share_vault);
    test_scenario::return_shared(saver_vault_reserve);

    // return to address
    test_scenario::return_to_address(User1, user1_saver_info);
    test_scenario::return_to_address(User1, user1_yoct);

    test_scenario::next_tx(&mut scenario, Admin);

    test_scenario::end(scenario);
    clock::destroy_for_testing(clock);
}

// #[test, expected_failure(abort_code = ::saver::saver_tests::ENotImplemented)]
// fun test_saver_fail() {
//     abort ENotImplemented
// }

