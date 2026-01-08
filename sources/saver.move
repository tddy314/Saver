/// Module: saver
module saver::saver;

use one::balance::{Self, Balance};
use one::coin::{Self, Coin, TreasuryCap, CoinMetadata};
use one::table::{Self, Table};
use saver::error::{Self, unAuthorize, notEnoughBalance, alreadyInitialize, freezeVault, overMaximumExpectedValue, mintingLimitExceed};
use saver::limiter::{Self, Limiter, LimiterConfig, get};
use std::option::{Self, Option};
use one::clock::Clock;
use one::object::{Self, UID};
use one::transfer::{Self};
use one::tx_context::{Self, TxContext};
use one::url::Url;
use one::transfer::freeze_object;
use one::clock;
use std::u128::min;

const BPS: u128 = 10000;
const FIXED_POINT_SCALAR: u128 = 1000000000000000000;

public struct AdapterCap has key, store {
    id: UID,
}

public struct Config has key {
    id: UID,
    admin: address,
    pendingAdmin: address,
    protocolFee: u128,
    protocolFeeReceiver: address,
    minimumCollateralization: u128
}


public struct AgentCap has key {
    id: UID,
    owner: address
}


public struct SentinelCap has key {
    id: UID,
    owner: address
}

public struct KeeperCap has key {
    id: UID,
    owner: address
}

public struct Vault<phantom T> has key { //NOTE T: Yield Token 
    id: UID,
    reserve: Balance<T>,
    decimals: u8,
    maximumLoss: u128,
    maximumExpectedValue: u128,
    creditUnlockRate: u128,
    activeBalance: u128,
    harvestableBalance: u128,
    totalShares: u128, 
    expectedValue: u128,
    pendingCredit: u128,
    distributedCredit: u128,
    lastDistribution: u64,
    accruedWeight: u128,
    enabled: bool
}

public struct UserInfo<phantom T, phantom S> has key { //NOTE T: Yield Token, S: Debt Token
    id: UID,
    debt: u128,
    profit: u128,
    owner: address,
    lastAccrueWeight: u128,
    sharesBalance: u128,
    mintAllowance: u128,
    withdrawAllowance: Table<address, u128>
}

public struct Minter<phantom S> has key { //NOTE S: Share token
    id: UID,
    treasury: TreasuryCap<S>,
    limiter: Limiter
}


// This object is use to limit users which debt token is allowed to mint from their deposited yield token
public struct YieldTokenToMint<phantom T, phantom S> has key {//NOTE T: Yield Token, S: Debt Token
    id: UID,
}


fun init(ctx: &mut TxContext) {
    let sender = ctx.sender();
    let config = Config {
        id: object::new(ctx),
        admin: sender,
        pendingAdmin: sender,
        protocolFee: 0,
        protocolFeeReceiver: sender,
        minimumCollateralization: 0
    };
    transfer::share_object(config);
}

entry fun create_yt_mint<T, S>(config: &Config, ctx: &mut TxContext) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    let new_ytm = YieldTokenToMint<T, S> {
        id: object::new(ctx),
    };
    transfer::share_object(new_ytm);
}

entry fun take_mint_cap<S>(
    treasury_cap: TreasuryCap<S>, 
    config: &Config,
    maximum: u128,
    minLimit: u128,
    duration: u128,
    limiterConfig: &LimiterConfig,
    clock: &Clock,
    ctx: &mut TxContext
) {
    assert!(ctx.sender() == config.admin, unAuthorize());
    let new_minter = Minter<S> {
        id: object::new(ctx),
        treasury: treasury_cap,
        limiter: limiter::create_linear_grow_limiter(maximum, duration, minLimit, limiterConfig, clock, ctx)
    };
    transfer::share_object(new_minter);
}

/// Admin Function 
entry fun propose_admin(config: &mut Config, new_admin: address, ctx: &TxContext) {
    let sender = ctx.sender();
    assert!(sender == config.admin, unAuthorize());
    config.pendingAdmin = new_admin;
}

entry fun claim_admin_role(config: &mut Config, ctx: &TxContext) {
    let sender = ctx.sender();
    assert!(sender == config.pendingAdmin, unAuthorize());
    assert!(sender != config.admin, unAuthorize());
    config.admin = config.pendingAdmin;
}

entry fun change_config(
    config: &mut Config, 
    mut new_protocol_fee: Option<u128>, 
    mut new_protocol_fee_receiver: Option<address>,
    mut new_minimum_collateralization: Option<u128>,
    ctx: &TxContext
) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    if (option::is_some(&new_protocol_fee)) {
        let nps = option::extract(&mut new_protocol_fee);
        config.protocolFee = nps;
    };

    if (option::is_some(&new_protocol_fee_receiver)) {
        let npfr = option::extract(&mut new_protocol_fee_receiver);
        config.protocolFeeReceiver = npfr;
    };

    if(option::is_some(&new_minimum_collateralization)) {
        let nmc = option::extract(&mut new_minimum_collateralization);
        config.minimumCollateralization = nmc;
    }
}

entry fun create_vault<T>(
    config: &Config,
    clock: &Clock,
    decimals: u8,
    maximumLoss: u128,
    maximumExpectedValue: u128,
    creditUnlockRate: u128,
    ctx: &mut TxContext
) {
    let sender = ctx.sender();
    assert!(sender == config.admin, unAuthorize());
    let vault = Vault<T> {
        id: object::new(ctx),
        reserve: balance::zero<T>(),
        decimals: decimals,
        maximumLoss: maximumLoss,
        maximumExpectedValue: maximumExpectedValue,
        creditUnlockRate: creditUnlockRate,
        activeBalance: 0,
        harvestableBalance: 0,
        totalShares: 0,
        expectedValue: 0,
        pendingCredit: 0,
        distributedCredit: 0,
        lastDistribution: clock::timestamp_ms(clock),
        accruedWeight: 0,
        enabled: true
    };
    transfer::share_object(vault);
}

entry fun change_vault<T>(
    config: &Config,
    vault: &mut Vault<T>,
    mut decimals: Option<u8>,
    mut maximum_loss: Option<u128>, 
    mut maximum_expected_value: Option<u128>,
    mut credit_unlock_rate: Option<u128>,
    ctx: &TxContext 
) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    if(option::is_some(&decimals)) {
        let decm = option::extract(&mut decimals);
        vault.decimals = decm;
    };
    if(option::is_some(&maximum_loss)) {
        let maxloss = option::extract(&mut maximum_loss);
        vault.maximumLoss = maxloss;
    };
    if(option::is_some(&maximum_expected_value)) {
        let mev = option::extract(&mut maximum_expected_value);
        vault.maximumExpectedValue = mev;
    };
    if(option::is_some(&credit_unlock_rate)) {
        let rate = option::extract(&mut credit_unlock_rate);
        vault.creditUnlockRate = rate;
    }
}

public fun take_adpter_cap(config: &Config, ctx: &mut TxContext): AdapterCap {
    let sender = ctx.sender();
    assert!(config.admin == sender, unAuthorize());
    let new_adapter_cap = AdapterCap {
        id: object::new(ctx)
    };
    new_adapter_cap
}



/// Users Function
entry fun init_user_info<T, S>(_: &YieldTokenToMint<T, S>, ctx: &mut TxContext) {
    let new_user = UserInfo<T, S> {
        id: object::new(ctx),
        debt: 0,
        profit: 0,
        owner: ctx.sender(),
        lastAccrueWeight:0,
        sharesBalance: 0,
        mintAllowance: 0,
        withdrawAllowance: table::new<address, u128>(ctx)
    };
    transfer::transfer(new_user, ctx.sender());
}

public fun deposit<T, S>(
    _: &AdapterCap, 
    _: &YieldTokenToMint<T, S>,
    token: Coin<T>, 
    price: u128,
    userInfo: &mut UserInfo<T, S>, 
    vault: &mut Vault<T>,
    clock: &Clock,
) {
    assert!(vault.enabled, freezeVault());
    let amount = coin::value(&token) as u128;
    let _ =i_deposit(amount, price, userInfo, vault, clock);
    let coin_balance = coin::into_balance(token);
    balance::join(&mut vault.reserve, coin_balance);   
}

public fun mint<T, S>(
    userInfo: &mut UserInfo<T, S>, 
    vault: &mut Vault<T>, 
    amount: u128
) {
    assert!(amount > 0, notEnoughBalance());

}


/// Internal

fun i_mint<T, S>(
    userInfo: &mut UserInfo<T, S>,
    vault: &mut Vault<T>,
    minter: &mut Minter<S>,
    clock: &Clock,
    amount: u128
) {
    i_check_minting_limit(amount, minter, clock);
}

fun i_deposit<T, S>(
    amount: u128,
    price: u128,
    userInfo: &mut UserInfo<T, S>,
    vault: &mut Vault<T>,
    clock: &Clock
): u128 {
    assert!(i_check_loss(price, vault.decimals, vault.activeBalance, vault.expectedValue, vault.maximumLoss));
    i_preemptively_harvest(vault, price);
    i_distribute_unlock_credit(vault, clock);
    i_poke(userInfo, vault);
    let shares = i_issue_shares_for_amount(userInfo, vault, amount, price);
    i_sync(vault, amount, price, true);
    let maximum_expected_value = vault.maximumExpectedValue;
    assert!(maximum_expected_value >= vault.expectedValue, overMaximumExpectedValue());

    // TODO: emit event

    shares
}

fun i_sync<T>(vault: &mut Vault<T>, amount: u128, price: u128, isAdd:bool) {
    let value = i_convert_yt_to_ut(price, amount, vault.decimals);
    if(isAdd == true) {
        vault.activeBalance = vault.activeBalance + amount;
        vault.expectedValue = vault.expectedValue + value;
    }
    else {
        vault.activeBalance = vault.activeBalance - amount;
        vault.expectedValue = vault.expectedValue - value;
    };
}

fun i_poke<T, S>(userInfo: &mut UserInfo<T, S>, vault: &Vault<T>) {
    let current_accrue_weighted = vault.accruedWeight;
    let user_last_accrue = userInfo.lastAccrueWeight;
    if(current_accrue_weighted == user_last_accrue) {
        return;
    };
    let user_balance = userInfo.sharesBalance;
    let unrealized_credit = (current_accrue_weighted - user_last_accrue) * user_balance / FIXED_POINT_SCALAR;

    let debt_or_profit = min(userInfo.debt, unrealized_credit);
    userInfo.debt = userInfo.debt - debt_or_profit; // need to minus debt first
    userInfo.profit = userInfo.profit + unrealized_credit - debt_or_profit; // add the remaining credit into profit
    userInfo.lastAccrueWeight = current_accrue_weighted;
}

fun i_distribute_unlock_credit<T>(vault: &mut Vault<T>, clock: &Clock) {
    let unlock_credit = i_calculate_unlocked_credit(vault, clock);
    if(unlock_credit == 0) {
        return;
    };
    vault.accruedWeight = vault.accruedWeight + unlock_credit * FIXED_POINT_SCALAR / vault.totalShares;
    vault.distributedCredit = vault.distributedCredit + unlock_credit;
}

fun i_calculate_unlocked_credit<T>(vault: &Vault<T>, clock: &Clock): u128 {
    let pending_credit = vault.pendingCredit;
    if(pending_credit == 0) {
        return 0;
    };
    let unlock_rate = vault.creditUnlockRate;
    let distributed_credit = vault.distributedCredit;
    let last_distributed_time = vault.lastDistribution;
    let percent_unlock = ((clock::timestamp_ms(clock) - last_distributed_time) as u128) * unlock_rate;
    if(percent_unlock < FIXED_POINT_SCALAR) {
        return pending_credit * percent_unlock / FIXED_POINT_SCALAR - distributed_credit;
    };
    pending_credit - distributed_credit
}


fun i_preemptively_harvest<T>(vault: &mut Vault<T>, price: u128) {
    let active_balance = vault.activeBalance;
    if(active_balance == 0) {
        return;
    };
    let current_value = i_convert_yt_to_ut(price, active_balance, vault.decimals);
    let expected_value = vault.expectedValue;
    if(current_value <= expected_value) {
        return;
    };
    let harvestable = i_convert_ut_to_yt(price, current_value - expected_value, vault.decimals);
    if(harvestable == 0) {
        return;
    };
    vault.activeBalance = vault.activeBalance - harvestable;
    vault.harvestableBalance = vault.harvestableBalance + harvestable;
}

fun i_check_loss(price: u128, decimals: u8, current: u128, expected: u128, maxloss: u128): bool {
    let loss = i_cal_loss(price, decimals, current, expected);
    if(loss > maxloss) {
        return false;
    };
    true
}

fun i_check_minting_limit<S>(amount: u128, minter: &Minter<S>, clock: &Clock) {
    let limit = limiter::get(&minter.limiter, clock);
    if(amount > limit) {
        abort mintingLimitExceed();
    }
}

fun i_cal_loss(price: u128, decimals: u8, current_active: u128, expected_value: u128): u128 {
    let current_value = i_convert_yt_to_ut(price, current_active, decimals);
    if(expected_value > current_value) {
        return (expected_value - current_value) * BPS / expected_value;
    };
    0
}

fun i_issue_shares_for_amount<T, S>(userInfo: &mut UserInfo<T, S>, vault: &mut Vault<T>, amount: u128, price: u128): u128 {
    let shares = i_convert_yt_to_sh(vault, amount, price);
    userInfo.sharesBalance = userInfo.sharesBalance + shares;
    vault.totalShares = vault.totalShares + shares;
    shares
}

fun i_convert_yt_to_sh<T>(vault: &Vault<T>, amount : u128, price: u128): u128 {
    if(vault.totalShares == 0) {
        return amount;
    };

    amount * vault.totalShares / i_calculate_unrealized_active_balance(vault, price)
}

fun i_convert_yt_to_ut(price: u128, amount: u128, decimals: u8): u128 {
    amount * price / 10u128.pow(decimals)
}

fun i_convert_ut_to_yt(price: u128, amount: u128, decimals: u8): u128 {
    amount * 10u128.pow(decimals) / price
}

fun i_calculate_unrealized_active_balance<T>(vault: &Vault<T>, price: u128): u128 {
    let active_balance = vault.activeBalance;
    if(active_balance == 0) {
        return 0;
    };
    let current_value = i_convert_yt_to_ut(price, active_balance, vault.decimals);
    let expected_value = vault.expectedValue;
    if(current_value <= expected_value) {
        return active_balance;
    };
    let harvestable = i_convert_ut_to_yt(price, current_value - expected_value, vault.decimals);
    active_balance - harvestable
}