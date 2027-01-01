// A `static` may point at itself, and statics at each other: each is there
// before any of them has its value.

use std::sync::atomic::{AtomicU32, Ordering};

struct State {
    name: &'static str,
    on_push: &'static State,
    on_coin: Option<&'static State>,
}

static LOCKED: State = State {
    name: "locked",
    on_push: &LOCKED,
    on_coin: Some(&OPEN),
};

static OPEN: State = State {
    name: "open",
    on_push: &LOCKED,
    on_coin: None,
};

struct Port {
    name: &'static str,
    to: &'static [&'static Port],
    calls: AtomicU32,
}

static HULL: Port = Port {
    name: "Hull",
    to: &[&LEITH, &HULL, &WICK],
    calls: AtomicU32::new(DAYS * 2),
};

static LEITH: Port = Port {
    name: "Leith",
    to: &[&HULL],
    calls: AtomicU32::new(DAYS),
};

// (not in the ring, but it has to be there when the ring is filled)
static WICK: Port = Port {
    name: NAMES[1],
    to: &[],
    calls: AtomicU32::new(0),
};

static NAMES: [&str; 2] = ["Wye", "Wick"];
const DAYS: u32 = 7;

fn busiest() -> &'static Port {
    static FIRST: Port = Port {
        name: "nowhere",
        to: &[&FIRST, &HULL],
        calls: AtomicU32::new(0),
    };
    let calls = |port: &&&Port| port.calls.load(Ordering::Relaxed);
    FIRST.to.iter().max_by_key(calls).copied().unwrap_or(&FIRST)
}

fn main() {
    let mut state = &LOCKED;
    for coin in [false, true, true, false, false] {
        state = if coin {
            state.on_coin.unwrap_or(state)
        } else {
            state.on_push
        };
        println!("{}", state.name);
    }
    println!("{}", std::ptr::eq(LOCKED.on_push, &LOCKED));

    for port in HULL.to {
        port.calls.fetch_add(1, Ordering::Relaxed);
        println!("{} {} {}", port.name, port.to.len(), port.calls.load(Ordering::Relaxed));
    }
    println!("{} {}", LEITH.to[0].calls.load(Ordering::Relaxed), busiest().name);
}
