module saver::template_adapter;

use saver::limiter::{Self, Limiter, LimiterAccessCap, LimiterConfig};
use saver::saver::{Self, AdapterCap, Config, UserInfo, Vault, Minter, KeeperCap};
use saver::error::{Self, unAuthorize, notEnoughBalance, alreadyInitialize, freezeVault};
use std::option::{Self, Option};
use one::clock::{Clock, Self};
use one::object::{Self, UID};
use one::transfer::{Self};
use one::tx_context::{Self, TxContext};
use one::coin::{Self, Coin, TreasuryCap, CoinMetadata};


public struct AdapterConfig has key {
    id: UID,
    adapter_cap: AdapterCap,
    admin: address,
}

public struct UnderlyingToken<phantom U, phantom T, phantom S> has key {
    id: UID,
    enable: bool,
    decimals: u8,
    dt_decimals: u8,
    limiter: Limiter,
    limiterCap: LimiterAccessCap,
}

public struct LiquidateLimiter<phantom U, phantom T, phantom S> has key {
    id: UID,
    limiter: Limiter,
}

public fun create_adapter_config(config: &Config, ctx: &mut TxContext) {
    let new_adapter_cap = saver::take_adapter_cap(config, ctx);
    let new_adapter_config = AdapterConfig {
        id: object::new(ctx),
        adapter_cap: new_adapter_cap,
        admin : ctx.sender()
    };
    transfer::share_object(new_adapter_config);
}

public fun create_underlying_token_object<U, T, S>(
    config: &AdapterConfig, 
    limiterConfig: &LimiterConfig,
    decimals: u8, 
    dt_decimals: u8,
    maximum: u128,
    minLimit: u128,
    duration: u128,
    clock: &Clock,
    ctx: &mut TxContext, 
) {
    let sender = ctx.sender();
    assert!(sender == config.admin, unAuthorize());
    let new_underlying = UnderlyingToken<U, T, S> {
        id: object::new(ctx),
        enable: true,
        decimals,
        dt_decimals,
        limiter: limiter::create_linear_grow_limiter(maximum, duration, minLimit, limiterConfig, clock, ctx),
        limiterCap: limiter::take_limiter_access_cap(limiterConfig, ctx)

    };
    transfer::share_object(new_underlying);
}

public fun create_liquidate_limiter<U, T, S>(
    config: &AdapterConfig,
    limiterConfig: &LimiterConfig,
    maximum: u128,
    minLimit: u128,
    duration: u128,
    clock: &Clock,
    ctx: &mut TxContext, 
) {
    let sender = ctx.sender();
    assert!(sender == config.admin, unAuthorize());
    let new_limiter =  LiquidateLimiter<U, T, S> {
        id: object::new(ctx),
        limiter: limiter::create_linear_grow_limiter(maximum, duration, minLimit, limiterConfig, clock, ctx),
    };
    transfer::share_object(new_limiter);
}

public fun deposit<T, S>(
    config: &AdapterConfig, 
    token: Coin<T>,
    userInfo: &mut UserInfo<T, S>, 
    vault: &mut Vault<T>, 
    minter: &mut Minter<S>,
    clock: &Clock,
  
) {
    let price = get_price();
    saver::deposit(
        &config.adapter_cap,
        token,
        price,
        userInfo,
        vault,
        minter,
        clock,
  
    );
}

public fun deposit_underlying<U, T, S>(
    ut: &UnderlyingToken<U, T, S>, 
    config: &AdapterConfig, 
    token: Coin<U>, 
    userInfo: &mut UserInfo<T, S>,
    vault: &mut Vault<T>,
    minter: &mut Minter<S>,
    clock: &Clock,
 
) {
    assert!(ut.enable == true, freezeVault());
    let yt_coin = wrap_ut_into_yt<U, T>(token);
    let price = get_price();
    saver::deposit(
        &config.adapter_cap,
        yt_coin,
        price,
        userInfo,
        vault,
        minter,
        clock,
  
    );
}

public fun mint<U, T, S>(
    ut: &UnderlyingToken<U, T ,S>,
    config: &AdapterConfig,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    amount: u64,
    recipient: address,
    ctx: &mut TxContext,
) {
    assert!(ut.enable == true, freezeVault());
    let price = get_price();
    let conversion_factor = 10u128.pow(ut.dt_decimals - ut.decimals);
    saver::mint(
        &config.adapter_cap,
        userInfo,
        minter,
        clock,
        amount,
        price,
        recipient,
        conversion_factor,
        ctx
    );
}

public fun burn<T, S>(
    config: &AdapterConfig,
    userInfo: &mut UserInfo<T, S>,
    token: Coin<S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    ctx: &mut TxContext
) {
    let price = get_price();
    saver::burn(
        &config.adapter_cap,
        userInfo,
        token,
        minter,
        clock,
        ctx
    );
}

public fun repay<U, T, S>(     
    config: &AdapterConfig,
    ut: &mut UnderlyingToken<U, T ,S>,
    mut token: Coin<U>,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    ctx: &mut TxContext
) {
    let amount = coin::value(&token);
    let price = get_price();
    let conversion_factor = 10u128.pow(ut.dt_decimals - ut.decimals);
    let amount_to_repay = saver::repay(
        &config.adapter_cap,
        amount,
        userInfo,
        minter,
        clock,
        price,
        conversion_factor
    );
 
    let current_repay_limit = limiter::get(&ut.limiter, clock);
    assert!(amount_to_repay as u128 <= current_repay_limit, 0);
    limiter::decrease(&ut.limiterCap, &mut ut.limiter, clock, amount_to_repay as u128);
   
    if(amount_to_repay < amount) {
        //let coin_to_repay = coin::split(&mut token, amount_to_repay, ctx);
        // TODO: chuyen token cho transmuter
        transfer::public_transfer(token, ctx.sender());
    }
    else {
        // TODO: chuyen token cho 
        transfer::public_transfer(token, ctx.sender())
    }
}

public fun liquidate<U, T, S> (
    config: &AdapterConfig,
    ut: &mut UnderlyingToken<U, T ,S>,
    userInfo: &mut UserInfo<T, S>,
    minter: &mut Minter<S>,
    clock: &Clock,
    shares: u128, 
    liquidationLimiter: &mut LiquidateLimiter<U, T, S>,
    minimumAmountOut: u128
) {
    let price = get_price();
    let conversion_factor = 10u128.pow(ut.dt_decimals - ut.decimals);
    let amount_ut = saver::liquidate(
        &config.adapter_cap,
        userInfo,
        minter,
        clock,
        price,
        shares,
        conversion_factor,
        minimumAmountOut
    );
    let limiter = &mut liquidationLimiter.limiter;
    let liquidation_limit = limiter::get(limiter, clock);
    assert!(amount_ut as u128 <= liquidation_limit, 0);
    limiter::decrease(&ut.limiterCap, limiter, clock, amount_ut as u128);
    //TODO: unwrap() and tranfer to transmuter
    // let ut = unwrap();
    // 
}

public fun harvest<U, T, S>(
    config: &AdapterConfig,
    ut: &mut UnderlyingToken<U, T ,S>,
    _: &KeeperCap,
    minter: &mut Minter<S>,
    clock: &Clock,
    price: u128,
    minimumAmountOut: u128,
) {
    let price = get_price();
    let conversion_factor = 10u128.pow(ut.dt_decimals - ut.decimals);
    let (distribute_amount, fee, fee_receiver, unwrap_amount) = saver::harvest<T, S>(
        &config.adapter_cap,
        _,
        minter,
        clock,
        price,
        minimumAmountOut,
        conversion_factor
    );
    // TODO: split token for fee receiver and transmuter
    let ut = unwrap<U, T>();
    abort 0
}

// TODO: Implement get_price function to get price between yield token and underlying token
fun get_price(): u128 {
    0
}

// TODO: implement this function to convert underlying token into yield token 
// this function must return a coin<YT> object
fun wrap_ut_into_yt<U, T>(token: Coin<U>): Coin<T>{
    abort 0
}


fun unwrap<U, T>(): Coin<U> {
    abort 0
}



