module saver::template_adapter;

use saver::saver::{Self, AdapterCap, Config, UserInfo, Vault, Minter};
use saver::error::{Self, unAuthorize, notEnoughBalance, alreadyInitialize, freezeVault};
use std::option::{Self, Option};
use one::clock::{Clock, Self};
use one::object::{Self, UID};
use one::transfer::{Self};
use one::tx_context::{Self, TxContext};
use one::coin::{Self, Coin, TreasuryCap, CoinMetadata};
use one::kiosk_extension::enable;

public struct AdapterConfig has key {
    id: UID,
    adapter_cap: AdapterCap,
    admin: address
}

public struct UnderlyingToken<phantom U, phantom T> has key {
    id: UID,
    enable: bool,
    decimals: u8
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

public fun create_underlying_token_object<U, T>(config: &AdapterConfig, ctx: &mut TxContext, decimals: u8) {
    let sender = ctx.sender();
    assert!(sender == config.admin, unAuthorize());
    let new_underlying = UnderlyingToken<U, T> {
        id: object::new(ctx),
        enable: true,
        decimals
    };
    transfer::share_object(new_underlying);
}

public fun deposit<T, S>(
    config: &AdapterConfig, 
    token: Coin<T>,
    userInfo: &mut UserInfo<S>, 
    vault: &mut Vault<T>, 
    minter: &mut Minter<S>,
    clock: &Clock,
    ctx: &mut TxContext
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
        ctx
    );
}

public fun deposit_underlying<U, T, S>(
    ut: &UnderlyingToken<U, T>, 
    config: &AdapterConfig, 
    token: Coin<U>, 
    userInfo: &mut UserInfo<S>,
    vault: &mut Vault<T>,
    minter: &mut Minter<S>,
    clock: &Clock,
    ctx: &mut TxContext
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
        ctx
    );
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




