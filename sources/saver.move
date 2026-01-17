/// Module: saver
/// //TODO: Refactor struct and variable name
module saver::saver;

use one::balance::{Self, Balance};
use one::coin::{Self, Coin, TreasuryCap, CoinMetadata};
use one::table::{Self, Table};
use saver::error::{Self, unAuthorize, notEnoughBalance, alreadyInitialize, freezeVault, overMaximumExpectedValue, mintingLimitExceed};
use saver::limiter::{Self, Limiter, LimiterConfig, get, LimiterAccessCap, take_limiter_access_cap};
use std::option::{Self, Option};
use one::clock::Clock;
use one::object::{Self, UID};
use one::transfer::{Self};
use one::tx_context::{Self, TxContext};
use one::clock;
use std::type_name::{Self, TypeName};
use std::u128::min;
use one::linked_table::{Self, LinkedTable};


const BPS: u128 = 10000;
const FIXED_POINT_SCALAR: u128 = 1000000000000000000;

public struct AdapterCap has key, store {
    id: UID,
}

public struct Config has key {
    id: UID,
    admin: address,
    pendingAdmin: address,
    // protocolFee: u128,
    // protocolFeeReceiver: address,
    // minimumCollateralization: u128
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
    // decimals: u8,
    // maximumLoss: u128,
    // maximumExpectedValue: u128,
    // creditUnlockRate: u128,
    // activeBalance: u128,
    // harvestableBalance: u128,
    // totalShares: u128, 
    // expectedValue: u128,
    // pendingCredit: u128,
    // distributedCredit: u128,
    // lastDistribution: u64,
    // accruedWeight: u128,
    // enabled: bool
}

public struct YieldTokenConfig has store {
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

public struct UserDepositInfo has store {
    lastAccrueWeight: u128,
    sharesBalance: u128,
    mintAllowance: u128,
    withdrawAllowance: Table<address, u128>
}

public struct UserInfo<phantom T, phantom S> has key { //NOTE S: Debt Token
    id: UID,
    debt: u128,
    profit: u128,
    owner: address,
    depositedToken: UserDepositInfo,
    // lastAccrueWeight: u128,
    // sharesBalance: u128,
    // mintAllowance: u128,
    // withdrawAllowance: Table<address, u128>,
}

public struct Minter<phantom S> has key { //NOTE S: Share token
    id: UID,
    treasury: TreasuryCap<S>,
    limiter: Limiter, //
    ytc: Table<TypeName, YieldTokenConfig>,
    protocolFee: u128,
    protocolFeeReceiver: address,
    minimumCollateralization: u128,
    limiterCap: LimiterAccessCap
}


fun init(ctx: &mut TxContext) {
    let sender = ctx.sender();
    let config = Config {
        id: object::new(ctx),
        admin: sender,
        pendingAdmin: sender,
    };
    transfer::share_object(config);
}


entry fun create_new_minter<S>(
    treasury_cap: TreasuryCap<S>, 
    config: &Config,
    maximum: u128,
    minLimit: u128,
    duration: u128,
    limiterConfig: &LimiterConfig,
    clock: &Clock,
    protocolFee: u128,
    protocolFeeReceiver: address,
    minimumCollateralization: u128,
    ctx: &mut TxContext
) {
    assert!(ctx.sender() == config.admin, unAuthorize());
    let new_minter = Minter<S> {
        id: object::new(ctx),
        treasury: treasury_cap,
        limiter: limiter::create_linear_grow_limiter(maximum, duration, minLimit, limiterConfig, clock, ctx),
        ytc: table::new<TypeName, YieldTokenConfig>(ctx),
        protocolFee,
        protocolFeeReceiver,
        minimumCollateralization,
        limiterCap: take_limiter_access_cap(limiterConfig, ctx)
    }; // TODO: add limiter cap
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

entry fun change_minter_config<S>(
    config: &Config,
    minter: &mut Minter<S>, 
    mut new_protocol_fee: Option<u128>, 
    mut new_protocol_fee_receiver: Option<address>,
    mut new_minimum_collateralization: Option<u128>,
    ctx: &TxContext
) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    if (option::is_some(&new_protocol_fee)) {
        let nps = option::extract(&mut new_protocol_fee);
        minter.protocolFee = nps;
    };

    if (option::is_some(&new_protocol_fee_receiver)) {
        let npfr = option::extract(&mut new_protocol_fee_receiver);
        minter.protocolFeeReceiver = npfr;
    };

    if(option::is_some(&new_minimum_collateralization)) {
        let nmc = option::extract(&mut new_minimum_collateralization);
        minter.minimumCollateralization = nmc;
    }
}

entry fun init_vault_reserve<T>(
    config: &Config,
    ctx: &mut TxContext
) {
    assert!(ctx.sender() == config.admin, unAuthorize());
        let vault = Vault<T> {
        id: object::new(ctx),
        reserve: balance::zero<T>(),
    };
    transfer::share_object(vault);
}

entry fun create_vault<T, S>( // accept a new token to be used to mint S
    config: &Config,
    clock: &Clock,
    minter: &mut Minter<S>,
    decimals: u8,
    maximumLoss: u128,
    maximumExpectedValue: u128,
    creditUnlockRate: u128,
    ctx: &mut TxContext
) {
    let tname = type_name::get<T>();
    assert!(!table::contains(&minter.ytc, tname), 0);
    let sender = ctx.sender();
    assert!(sender == config.admin, unAuthorize());

    let token_config = YieldTokenConfig {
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
    table::add(&mut minter.ytc, tname, token_config);
    
}

entry fun change_minter<T, S>(
    config: &Config,
    minter: &mut Minter<S>,
    mut decimals: Option<u8>,
    mut maximum_loss: Option<u128>, 
    mut maximum_expected_value: Option<u128>,
    mut credit_unlock_rate: Option<u128>,
    mut enabled: Option<bool>,
    ctx: &TxContext 
) {
    let tname = type_name::get<T>();
    assert!(table::contains(&minter.ytc, tname), 0);
    assert!(config.admin == ctx.sender(), unAuthorize());
    let vault = table::borrow_mut(&mut minter.ytc, tname);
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
    };
    if(option::is_some(&enabled)) {
        let enb = option::extract(&mut enabled);
        vault.enabled = enb
    }
}

public fun take_adapter_cap(config: &Config, ctx: &mut TxContext): AdapterCap {
    let sender = ctx.sender();
    assert!(config.admin == sender, unAuthorize());
    let new_adapter_cap = AdapterCap {
        id: object::new(ctx)
    };
    new_adapter_cap
}

public fun snap<T, S>(
    _: &AdapterCap,
    minter: &mut Minter<S>,
    price: u128,
    ctx: &TxContext
) {
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    let expected_value= i_convert_yt_to_ut(price, yt_info.activeBalance, yt_info.decimals);
    yt_info.expectedValue = expected_value;
}


/// Users Function
entry fun init_user_info<T, S>(minter: &Minter<S>, ctx: &mut TxContext) {
    let tname = type_name::get<T>();
    assert!(table::contains(&minter.ytc, tname), 0);
    let new_user = UserInfo<T, S> {
        id: object::new(ctx),
        debt: 0,
        profit: 0,
        owner: ctx.sender(),
        depositedToken: UserDepositInfo {
            lastAccrueWeight: 0,
            sharesBalance: 0,
            mintAllowance: 0,
            withdrawAllowance: table::new<address, u128>(ctx)
        },
     
    };
    transfer::transfer(new_user, ctx.sender());
}
 

public fun deposit<T, S>(
    _: &AdapterCap, 
    token: Coin<T>, 
    price: u128,
    userInfo: &mut UserInfo<T, S>, 
    vault: &mut Vault<T>,
    minter: &mut Minter<S>,
    clock: &Clock,
) {
    let tname = type_name::get<T>();
    assert!(table::contains(&minter.ytc, tname), 0);
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    let user_yt_info = &mut userInfo.depositedToken;
    assert!(yt_info.enabled, freezeVault());
    let amount = coin::value(&token) as u128;
    let _ = i_deposit(&mut userInfo.debt, &mut userInfo.profit, amount, price, user_yt_info, yt_info, clock);
    let coin_balance = coin::into_balance(token);
    balance::join(&mut vault.reserve, coin_balance);   
}

public fun mint<T, S>(
    _: &AdapterCap,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    amount: u64,
    price: u128,
    recipient: address,
    conversionFactor: u128,
    ctx: &mut TxContext
) {
    assert!(amount > 0, notEnoughBalance());
    i_mint(userInfo, minter, clock, amount, price, recipient, conversionFactor, ctx);
}

public fun burn<T, S>(
    _: &AdapterCap,
    userInfo: &mut UserInfo<T, S>,
    mut token: Coin<S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    ctx: &mut TxContext
) {
    let amount = coin::value(&token);
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    i_distribute_unlock_credit(yt_info, clock);
    i_poke(&mut userInfo.debt, &mut userInfo.profit, &mut userInfo.depositedToken, yt_info);
    let debt = userInfo.debt;
    if(debt == 0) {
        transfer::public_transfer(token, ctx.sender());
        return;
    };
    let credit = min(amount as u128, debt);
    userInfo.debt = userInfo.debt - credit;
    let amount_left = amount as u128 - credit;
    limiter::increase(&minter.limiterCap, &mut minter.limiter, clock, credit as u128);
    if(amount_left > 0) { 
        let burn_coin = coin::split(&mut token, credit as u64, ctx);
        coin::burn(&mut minter.treasury, burn_coin);
        transfer::public_transfer(token, ctx.sender());
    }
    else {
        coin::burn(&mut minter.treasury, token);
    }

}

public fun repay<T, S>(
    _: &AdapterCap,
    amount: u64,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    price: u128,
    conversionFactor: u128
): u64 {
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    assert!(amount > 0, 0);
    i_distribute_unlock_credit(yt_info, clock);
    i_poke(&mut userInfo.debt, &mut userInfo.profit, &mut userInfo.depositedToken, yt_info);
    let debt = userInfo.debt;
    if(debt == 0) {
        return 0;
    };
    let maximum_amount = i_normalize_dt_to_ut(debt, conversionFactor);
    let actual_amount = min(amount as u128, maximum_amount);
    // TODO: check repay limiter -> call sang adapte (hoac check sau khi tra ve)

    let credit = i_normalize_ut_to_dt(actual_amount, conversionFactor);
    userInfo.debt = userInfo.debt - credit;

    // TODO: decrease repay limit

    // TODO: transfer token cho transmuter

    // TODO: emit event

    
    actual_amount as u64
}

public fun liquidate<T, S>(
    _: &AdapterCap,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    price: u128,
    shares: u128,
    conversionFactor: u128,
    minimumAmountOut: u128
): u128 {
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    assert!(i_check_loss(price, yt_info.decimals, yt_info.activeBalance, yt_info.expectedValue, yt_info.maximumLoss));
    let (unrealized_debt, unrealize_profit) = i_calculate_unrealized_debt_profit(
        userInfo,
        yt_info,
        clock
    );
    assert!(unrealized_debt > 0, 0);
    let maximum_shares = i_convert_ut_to_sh(
        yt_info,
        i_normalize_dt_to_ut(unrealized_debt, conversionFactor),
        price
    );

    let actual_shares = min(shares, maximum_shares);
    let amount_yt = i_convert_sh_to_yt(yt_info, actual_shares, price);
    let amount_ut = i_convert_yt_to_ut(price, amount_yt, yt_info.decimals);
    assert!(amount_ut >= minimumAmountOut, 0);
    // TODO: unwrap yt

    assert!(amount_ut > 0, 0);

    // TODO: liquidation limiter check + decrease
    i_preemptively_harvest(yt_info, price);
    i_distribute_unlock_credit(yt_info, clock);
    let credit = i_normalize_ut_to_dt(amount_ut, conversionFactor);
    i_poke(&mut userInfo.debt, &mut userInfo.profit, &mut userInfo.depositedToken, yt_info);
    i_burn_shares(&mut userInfo.depositedToken, yt_info, actual_shares);
    userInfo.debt = userInfo.debt - credit;
    i_sync(yt_info, amount_yt, price, false);

    // TODO: transfer ut to transmuter
    i_validate(yt_info, userInfo, minter.minimumCollateralization, conversionFactor, price);

    amount_ut

}

public fun harvest<T, S>(
    _: &AdapterCap,
    _: &KeeperCap,
    minter: &mut Minter<S>,
    clock: &Clock,
    price: u128,
    minimumAmountOut: u128,
    conversionFactor: u128
): (u128, u128, address, u128) {
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    i_preemptively_harvest(yt_info, price);
    let harvestable_amount = yt_info.harvestableBalance;
    yt_info.harvestableBalance = 0;
    assert!(harvestable_amount != 0, 0);
    let amount_ut = i_convert_yt_to_ut(price, harvestable_amount, yt_info.decimals);  

    assert!(amount_ut >= minimumAmountOut, 0);

    let fee_amount = amount_ut * minter.protocolFee / BPS;
    let distribute_amount = amount_ut - fee_amount;
    let credit = i_normalize_ut_to_dt(distribute_amount, conversionFactor);
    i_distribute_credit(yt_info, credit, clock);

    // TODO: transfer fee cho fee receiver
    // TODO: transfer distributeamount cho transmuter

    //TODO: emit event

    (distribute_amount, fee_amount, minter.protocolFeeReceiver, harvestable_amount)
}

public fun withdraw<T, S>(
    _: &AdapterCap,
    vault: &mut Vault<T>,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    shares: u128,
    price: u128,
    recipient: address,
    conversionFactor: u128,
    ctx: &mut TxContext
) {
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    let amount_yt = i_withdraw(
        yt_info,
        userInfo,
        clock,
        shares,
        price,
        conversionFactor,
        minter.minimumCollateralization
    );
    let balance_receive = balance::split(&mut vault.reserve, amount_yt as u64);
    let coin_receive = coin::from_balance(balance_receive, ctx);
    transfer::public_transfer(coin_receive, recipient);
}

/// Internal

fun i_mint<T, S>(
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    amount: u64,
    price: u128,
    recipient: address,
    conversionFactor: u128,
    ctx: &mut TxContext
) {
    let tname = type_name::get<T>();
    let yt_info = table::borrow_mut(&mut minter.ytc, tname);
    i_check_minting_limit(amount, &minter.limiter, clock);
    i_preemptively_harvest(yt_info, price);
    i_distribute_unlock_credit(yt_info, clock);
    i_poke(&mut userInfo.debt, &mut userInfo.profit, &mut userInfo.depositedToken, yt_info);
    i_update_debt(&mut userInfo.debt, &mut userInfo.profit, amount);
    i_validate(yt_info, userInfo, minter.minimumCollateralization, conversionFactor, price);
    
    limiter::decrease(&minter.limiterCap, &mut minter.limiter, clock, amount as u128);
    let coin = coin::mint(&mut minter.treasury, amount, ctx);
    transfer::public_transfer(coin, recipient);

    // TODO: emit even
}

fun i_deposit(
    userDebt: &mut u128,
    userProfit: &mut u128,
    amount: u128,
    price: u128,
    userInfo: &mut UserDepositInfo,
    vault: &mut YieldTokenConfig,
    clock: &Clock
): u128 {
    assert!(i_check_loss(price, vault.decimals, vault.activeBalance, vault.expectedValue, vault.maximumLoss));
    i_preemptively_harvest(vault, price);
    i_distribute_unlock_credit(vault, clock); 
    i_poke(userDebt, userProfit, userInfo, vault);
    let shares = i_issue_shares_for_amount(userInfo, vault, amount, price);
    i_sync(vault, amount, price, true);
    let maximum_expected_value = vault.maximumExpectedValue;
    assert!(maximum_expected_value >= vault.expectedValue, overMaximumExpectedValue());

    // TODO: emit event

    shares
}

fun i_withdraw<T, S>(
    yt: &mut YieldTokenConfig,
    userInfo: &mut UserInfo<T, S>,
    clock: &Clock,
    shares: u128,
    price: u128,
    conversionFactor: u128,
    minimumCollateralization: u128
): u128 {
    assert!(shares <= userInfo.depositedToken.sharesBalance, 0);
    i_preemptively_harvest(yt, price);
    i_distribute_unlock_credit(yt, clock);
    let amount_yt = i_convert_sh_to_yt(yt, shares, price);
    i_poke(&mut userInfo.debt, &mut userInfo.profit, &mut userInfo.depositedToken, yt);
    i_burn_shares(&mut userInfo.depositedToken, yt, shares);
    i_sync(yt, amount_yt, price, false);
    i_validate(yt, userInfo, minimumCollateralization, conversionFactor, price);
    amount_yt
}

fun i_sync(vault: &mut YieldTokenConfig, amount: u128, price: u128, isAdd:bool) {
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

fun i_poke(userDebt: &mut u128, userProfit: &mut u128, userInfo: &mut UserDepositInfo, vault: &YieldTokenConfig) {
    let current_accrue_weighted = vault.accruedWeight;
    let user_last_accrue = userInfo.lastAccrueWeight;
    if(current_accrue_weighted == user_last_accrue) {
        return;
    };
    let user_balance = userInfo.sharesBalance;
    let unrealized_credit = (current_accrue_weighted - user_last_accrue) * user_balance / FIXED_POINT_SCALAR;

    let debt_or_profit = min(*userDebt, unrealized_credit);
    *userDebt = *userDebt - debt_or_profit; // need to minus debt first
    *userProfit = *userProfit + unrealized_credit - debt_or_profit; // add the remaining credit into profit
    userInfo.lastAccrueWeight = current_accrue_weighted;
}

fun i_distribute_unlock_credit(vault: &mut YieldTokenConfig, clock: &Clock) {
    let unlock_credit = i_calculate_unlocked_credit(vault, clock);
    if(unlock_credit == 0) {
        return;
    };
    vault.accruedWeight = vault.accruedWeight + unlock_credit * FIXED_POINT_SCALAR / vault.totalShares;
    vault.distributedCredit = vault.distributedCredit + unlock_credit;
}

fun i_calculate_unlocked_credit(vault: &YieldTokenConfig, clock: &Clock): u128 {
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

fun i_validate<T, S>(
    vault: &YieldTokenConfig,
    userInfo: &UserInfo<T, S>,
    minimumCollateralization: u128,
    conversionFactor: u128,
    price: u128
) {
   let debt = userInfo.debt;
   if(debt == 0) return;
   let collateralization = i_total_value(vault, userInfo.debt, conversionFactor, userInfo.depositedToken.sharesBalance, price) * FIXED_POINT_SCALAR / debt;

   assert!(collateralization >= minimumCollateralization, 0);
}

fun i_total_value(
    vault: &YieldTokenConfig,
    debt: u128, 
    conversionFactor: u128, 
    shares: u128,
    price: u128
): u128 {
    let amount_ut = i_convert_sh_to_ut(vault, shares, price);
    i_normalize_ut_to_dt(amount_ut, conversionFactor)
}

fun i_preemptively_harvest(vault: &mut YieldTokenConfig, price: u128) {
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

fun i_update_debt(debt: &mut u128, profit: &mut u128, amount: u64) {
    let amount = amount as u128;
    let amount_profit_to_cover = min(*profit, amount);
    *profit = *profit - amount_profit_to_cover;
    *debt = *debt + amount - amount_profit_to_cover;
}

fun i_check_minting_limit(amount: u64, limiter: &Limiter, clock: &Clock) {
    let limit = limiter::get(limiter, clock);
    if(amount as u128 > limit) {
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

fun i_issue_shares_for_amount(userInfo: &mut UserDepositInfo, vault: &mut YieldTokenConfig, amount: u128, price: u128): u128 {
    let shares = i_convert_yt_to_sh(vault, amount, price);
    userInfo.sharesBalance = userInfo.sharesBalance + shares;
    vault.totalShares = vault.totalShares + shares;
    shares
}

fun i_convert_yt_to_sh(vault: &YieldTokenConfig, amount : u128, price: u128): u128 {
    if(vault.totalShares == 0) {
        return amount;
    };

    amount * vault.totalShares / i_calculate_unrealized_active_balance(vault, price)
}

fun i_convert_sh_to_yt(vault: &YieldTokenConfig, shares : u128, price: u128): u128 {
    if(vault.totalShares == 0) {
        return shares;
    };

    shares * i_calculate_unrealized_active_balance(vault, price) / vault.totalShares
}

fun i_convert_sh_to_ut(vault: &YieldTokenConfig, amount : u128, price: u128): u128 {
    let amount_yt = i_convert_sh_to_yt(vault, amount, price);
    i_convert_yt_to_ut(price, amount_yt, vault.decimals)
}

fun i_convert_ut_to_sh(vault: &YieldTokenConfig, amount : u128, price: u128): u128 {
    let amount_yt = i_convert_ut_to_yt(price, amount, vault.decimals);
    i_convert_yt_to_sh(vault, amount_yt, price)
}

fun i_convert_yt_to_ut(price: u128, amount: u128, decimals: u8): u128 {
    amount * price / 10u128.pow(decimals)
}

fun i_convert_ut_to_yt(price: u128, amount: u128, decimals: u8): u128 {
    amount * 10u128.pow(decimals) / price
}

fun i_normalize_dt_to_ut(amount: u128, conversionFactor: u128): u128 {
    amount / conversionFactor
}

fun i_normalize_ut_to_dt(amount: u128, conversionFactor: u128): u128 {
    amount * conversionFactor
}

fun i_calculate_unrealized_active_balance(vault: &YieldTokenConfig, price: u128): u128 {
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

fun i_calculate_unrealized_debt_profit<T, S>(
    userInfo: &UserInfo<T, S>, 
    yt: &YieldTokenConfig, 
    clock: &Clock
): (u128, u128){
    let mut debt = userInfo.debt;
    let mut profit = userInfo.profit;
    let mut current_weight = yt.accruedWeight;
    let user_last_accrue_weight = userInfo.depositedToken.lastAccrueWeight;
    let unlock_credit = i_calculate_unlocked_credit(yt, clock);
    if(unlock_credit > 0) {
        current_weight = current_weight + unlock_credit * FIXED_POINT_SCALAR / yt.totalShares;
    };
    if(current_weight == user_last_accrue_weight) {
        return (0, 0);
    };
    let user_share_balance = userInfo.depositedToken.sharesBalance;
    let unrealized_credit = (current_weight - user_last_accrue_weight) * user_share_balance / FIXED_POINT_SCALAR;
    debt = debt - min(debt, unrealized_credit);
    profit = profit + unrealized_credit - min(debt, unrealized_credit);
    (debt, profit)
}

fun i_burn_shares(
    userDeposited: &mut UserDepositInfo,
    yt_info: &mut YieldTokenConfig,
    amount: u128
) {
    userDeposited.sharesBalance = userDeposited.sharesBalance - amount;
    yt_info.totalShares = yt_info.totalShares - amount;
}

fun i_distribute_credit(
    yt: &mut YieldTokenConfig, 
    amount: u128, 
    clock: &Clock,
) {
    let pending_credit = yt.pendingCredit;
    let distributed_credit = yt.distributedCredit;
    let unlocked_credit = i_calculate_unlocked_credit(yt, clock);
    let locked_credit = pending_credit - distributed_credit - unlocked_credit;

    if(unlocked_credit > 0) {
        yt.accruedWeight = yt.accruedWeight + unlocked_credit * FIXED_POINT_SCALAR / yt.totalShares;
    };

    yt.pendingCredit = amount + locked_credit;
    yt.distributedCredit = 0;
    yt.lastDistribution = clock::timestamp_ms(clock);
}

// fun i_preemptively_harvest_desposited<S>(
//     minter: &mut Minter<S>, 
//     userInfo: &mut UserInfo<S>, 
//     price: u128
// ) {
//     let user_token_list = &userInfo.depositedToken;
//     let mut key_opt = linked_table::front(user_token_list);
//     while(option::is_some(key_opt)) {
//         let key = *option::borrow(key_opt);
//         let value = linked_table::borrow(user_token_list, key);
//         //..
//         i_preemptively_harvest(table::borrow_mut(&mut minter.ytc, key), price);
//         key_opt = linked_table::next(user_token_list, key);
//     }
// }

// fun i_init_user_new_token_info<T, S>( 
//     minter: &Minter<S>,
//     userInfo: &mut UserInfo<S>,
//     ctx: &mut TxContext
// ) {
//     let tname = type_name::get<T>();
//     assert!(table::contains(&minter.ytc, tname), 0);
//     assert!(!linked_table::contains(&userInfo.depositedToken, tname), 0);
//     let new_token_info = UserDepositInfo {
//         lastAccrueWeight: 0,
//         sharesBalance: 0,
//         mintAllowance: 0,
//         withdrawAllowance: table::new<address, u128>(ctx)
//     };
//     linked_table::push_back(&mut userInfo.depositedToken, tname, new_token_info);
// }

// fun i_remove_token_from_user_info<T, S>(
//     userInfo: &mut UserInfo<S>,
// ) {
//     let tname = type_name::get<T>();
//     assert!(linked_table::contains(&userInfo.depositedToken, tname), 0);
//     let UserDepositInfo {
//         lastAccrueWeight,
//         sharesBalance,
//         mintAllowance,
//         withdrawAllowance
//     } = linked_table::remove(&mut userInfo.depositedToken, tname);
//     table::drop(withdrawAllowance);
// }
//TODO: test deposit before implement the other feature