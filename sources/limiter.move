module saver::limiter;

use one::object::{Self, UID};
use saver::error::{invalidDuration, invalidMaximum, unAuthorize};
use one::clock::{Self, Clock};
use std::u128::{min, max};

public struct LimiterConfig has key {
    id: UID,
    admin: address
}

public struct Limiter has key, store {
    id: UID,
    maximum: u128,
    rate: u128,
    lastValue: u128,
    lastUpdateTime: u64,
    minLimit: u128
}

public struct LimiterAccessCap has key, store {
    id: UID,
}

const COOLDOWN_TIME: u128 = 0; //TODO: Set a suitable cooldown time
const FIXED_POINT_SCALAR: u128 = 1000000000000000000;

fun init(ctx: &mut TxContext) {
    let sender = ctx.sender();
    let config = LimiterConfig {
        id: object::new(ctx),
        admin: sender
    };
    transfer::transfer(config, sender);
}

public fun create_linear_grow_limiter(
    maximum: u128, 
    duration: u128,
    minLimit: u128,
    config: &LimiterConfig,
    clock: &Clock,
    ctx: &mut TxContext
): Limiter {
    assert!(config.admin == ctx.sender(), unAuthorize());
    assert!(duration <= COOLDOWN_TIME, invalidDuration());
    assert!(maximum >= minLimit, invalidMaximum());
    let new_limiter = Limiter {
        id: object::new(ctx),
        maximum,
        rate : maximum * FIXED_POINT_SCALAR / duration,
        lastValue: maximum,
        lastUpdateTime: clock::timestamp_ms(clock),
        minLimit
    };
    new_limiter
}

entry fun configure(config: &LimiterConfig, limiter: &mut Limiter, maximum: u128, duration: u128, ctx: &TxContext) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    assert!(duration <= COOLDOWN_TIME, invalidDuration());
    assert!(maximum >= limiter.minLimit, invalidMaximum());
    limiter.lastValue = max(limiter.lastValue, maximum);
    limiter.maximum = maximum;
    limiter.rate = maximum * FIXED_POINT_SCALAR / duration;
}

entry fun update(
    //config: &LimiterConfig,
    limiter: &mut Limiter,
    clock: &Clock
) {
    limiter.lastValue = get(limiter, clock);
    limiter.lastUpdateTime = clock::timestamp_ms(clock);
}

entry fun decrease(
    config: &LimiterConfig,
    limiter: &mut Limiter,
    clock: &Clock,
    amount: u128,
    ctx: &TxContext
) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    let value = get(limiter, clock);
    limiter.lastValue = value - amount;
    limiter.lastUpdateTime = clock::timestamp_ms(clock);
}

entry fun increase(
    config: &LimiterConfig,
    limiter: &mut Limiter,
    clock: &Clock,
    amount: u128,
    ctx: &TxContext
) {
    assert!(config.admin == ctx.sender(), unAuthorize());
    let value = get(limiter, clock);
    limiter.lastValue = value + amount;
    limiter.lastUpdateTime = clock::timestamp_ms(clock);

}

public fun get(limiter: &Limiter, clock: &Clock): u128 {
    let elapsed = clock::timestamp_ms(clock) - limiter.lastUpdateTime;
    if(elapsed == 0) {
        return limiter.lastValue;
    };
    let delta = (elapsed as u128) * limiter.rate / FIXED_POINT_SCALAR;
    let value = limiter.lastValue + delta;
    min(value, limiter.maximum)
}

public fun take_limiter_access_cap(config: &LimiterConfig, ctx: &mut TxContext): LimiterAccessCap {
    assert!(config.admin == ctx.sender(), unAuthorize());
    let new_cap = LimiterAccessCap {
        id: object::new(ctx)
    };
    new_cap
}