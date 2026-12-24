// A closure owns what it takes by value, and lets go of it when it is dropped.

use std::cell::Cell;
use std::rc::Rc;

struct Lamp {
    name: &'static str,
    wick: String,
    watts: u32,
}

impl Lamp {
    fn glow(&self) -> u32 {
        self.watts * 2
    }
}

impl Drop for Lamp {
    fn drop(&mut self) {
        println!("  {} goes dark", self.name);
    }
}

#[derive(Clone)]
struct Pair {
    left: Lamp,
    right: Lamp,
    tag: String,
}

fn light(name: &'static str) -> Lamp {
    println!("  {} is lit", name);
    Lamp { name, wick: String::from("cotton"), watts: 5 }
}

fn pair(left: &'static str, right: &'static str) -> Pair {
    Pair { left: light(left), right: light(right), tag: format!("{}+{}", left, right) }
}

impl Clone for Lamp {
    fn clone(&self) -> Lamp {
        println!("  another {} is lit", self.name);
        Lamp { name: self.name, wick: self.wick.clone(), watts: self.watts + 1 }
    }
}

fn both_ways<F: FnMut() -> i32 + Clone>(mut f: F) -> i32 {
    let mut g = f.clone();
    f() * 100 + g() + g()
}

// the lamp lives as long as the closure that was given it
fn keeper(lamp: Lamp) -> impl Fn() -> u32 {
    move || lamp.glow()
}

fn boxed_keeper(lamp: Lamp) -> Box<dyn Fn() -> usize> {
    Box::new(move || lamp.wick.len())
}

// only a number is taken: the lamp goes dark when this returns
fn rating(lamp: Lamp) -> impl Fn() -> u32 {
    move || lamp.watts + 1
}

// no `move`, but the closure uses the lamp up, so it has to own it
fn snuffer(lamp: Lamp) -> impl FnOnce() -> &'static str {
    || {
        let gone = lamp;
        gone.name
    }
}

fn run_once<F: FnOnce() -> u32>(job: F) -> u32 {
    println!("  running");
    let n = job();
    println!("  ran");
    n
}

fn hold<F: Fn() -> u32>(job: F) -> u32 {
    println!("  holding");
    let n = job() + job();
    println!("  held");
    n
}

fn call_twice<F: Fn(i32) -> i32>(f: F, x: i32) -> i32 {
    f(f(x))
}

fn apply(f: fn(i32) -> i32, x: i32) -> i32 {
    f(x)
}

fn double(x: i32) -> i32 {
    x * 2
}

fn brightness(pair: &Pair) -> u32 {
    pair.left.glow() + pair.right.glow()
}

// one closure is given to another, and that one is what comes back
fn relay(lamp: Lamp) -> impl Fn() -> u32 {
    let inner = move || lamp.glow();
    println!("  the inner one is made");
    let outer = move || inner() + 1;
    println!("  and the outer");
    outer
}

// no `move`, but the inner closure is used up in the outer one, which has to own it
fn hand_on(lamp: Lamp) -> impl FnOnce() -> u32 {
    let inner = move || lamp.glow();
    println!("  the inner one is made");
    let outer = || {
        let mine = inner;
        mine() + 2
    };
    outer
}

// each of these is given a closure to keep; a reference to one will do, and is all that is kept
fn shown(job: impl Fn() -> u32) -> u32 {
    job() + 1
}

fn passed_along(job: &dyn Fn() -> u32) -> u32 {
    shown(job) + 10
}

fn wound(mut turn: impl FnMut() -> u32) -> u32 {
    turn() + turn()
}

fn advance(steps: &mut (i32, i32), by: i32) -> i32 {
    steps.0 += 1;
    steps.1 += by;
    steps.0 * 100 + steps.1
}

struct Panel {
    name: &'static str,
    switches: Vec<Box<dyn Fn() -> i32>>,
}

fn main() {
    println!("a closure that was given a lamp");
    {
        let lamp = light("anchor");
        let other = light("stern");
        let glow = move || lamp.glow();
        println!("  {} {}", glow(), glow());
        drop(glow);
        println!("  the closure is gone, {} burns on", other.name);
    }

    println!("a closure that only took a number");
    {
        let lamp = light("bow");
        let watts = move || lamp.watts + 1;
        println!("  {}", watts());
        drop(watts);
        println!("  the closure is gone, {} burns on", lamp.name);
    }

    println!("a closure that took the wick, and the lamp with it");
    {
        let lamp = light("cabin");
        let length = move || lamp.wick.len();
        println!("  {}", length());
        drop(length);
        println!("  the closure is gone");
    }

    println!("out of the function that made it");
    {
        let glow = keeper(light("masthead"));
        println!("  back with the closure");
        println!("  {}", glow());
        let wick = boxed_keeper(light("deck"));
        println!("  {}", wick());
        drop(glow);
        println!("  one closure left");
        let watts = rating(light("engine room"));
        println!("  {}", watts());
        let snuff = snuffer(light("forepeak"));
        println!("  about to snuff");
        println!("  {} was snuffed", snuff());
        let unused = snuffer(light("hold"));
        println!("  this one is never called");
        let _ = &unused;
    }

    println!("part of a pair");
    {
        let both = pair("port", "starboard");
        let watts = move || both.left.watts;
        println!("  {}", watts());
        drop(watts);
        println!("  nothing was taken");
        let wick = move || both.right.wick.len();
        println!("  {}", wick());
        drop(wick);
        println!("  one lamp was taken, and {} is still here", both.tag);
    }

    println!("in the order they are named, fields in their own order");
    {
        let x = light("x");
        let y = light("y");
        let both = pair("left", "right");
        let z = light("z");
        let all = move || z.glow() + both.right.glow() + x.glow() + both.left.glow() + y.glow();
        println!("  {}", all());
        drop(all);
        println!("  the closure is gone, {} is still here", both.tag);
    }

    println!("a closure that uses up what it took");
    {
        let lamp = light("galley");
        let spare = light("heads");
        let snuff = || drop(lamp);
        println!("  about to snuff");
        snuff();
        println!("  snuffed");
        let never = || drop(spare);
        println!("  this one is never called");
        let _ = &never;
    }

    println!("a closure that uses up part of what it was near");
    {
        let both = pair("inner", "outer");
        let take = || {
            let taken = both.left;
            taken.watts
        };
        println!("  {} is still here", both.right.name);
        drop(take);
        println!("  never called");
        let other = pair("jib", "kedge");
        let unpack = || {
            let Pair { right, .. } = other;
            right.watts
        };
        println!("  {} is still here", other.left.name);
        println!("  {}", unpack());
        println!("  called");
    }

    println!("used once: what is left goes when the call is over");
    {
        let first = light("locker");
        let second = light("mess");
        let job = move || {
            drop(first);
            second.glow()
        };
        println!("  made");
        let n = job();
        println!("  called: {}", n);
    }

    println!("handed to a function");
    {
        let lamp = light("navigation");
        let n = run_once(move || lamp.glow());
        println!("  {}", n);
        let lamp = light("orlop");
        let m = run_once(|| {
            let taken = lamp;
            taken.glow()
        });
        println!("  {}", m);
        let lamp = light("pantry");
        let k = hold(move || lamp.glow());
        println!("  {}", k);
        let lamp = light("quarterdeck");
        let boxed: Box<dyn FnOnce() -> u32> = Box::new(move || lamp.glow());
        println!("  boxed");
        println!("  {}", boxed());
        println!("  unboxed");
    }

    println!("counted");
    {
        let tally = Rc::new(Cell::new(0));
        let mine = Rc::clone(&tally);
        let bump = move |by: i32| mine.set(mine.get() + by);
        bump(2);
        bump(5);
        println!("  {} with {} holders", tally.get(), Rc::strong_count(&tally));
        drop(bump);
        println!("  {} with {} holders", tally.get(), Rc::strong_count(&tally));

        let mut panel = Panel { name: "bridge", switches: Vec::new() };
        for step in 1..=3 {
            let shared = Rc::clone(&tally);
            panel.switches.push(Box::new(move || {
                shared.set(shared.get() + step);
                shared.get()
            }));
        }
        println!("  {} holders", Rc::strong_count(&tally));
        let readings: Vec<i32> = panel.switches.iter().map(|switch| switch()).collect();
        println!("  {} reads {:?}", panel.name, readings);
        panel.switches.pop();
        println!("  {} holders", Rc::strong_count(&tally));
        drop(panel);
        println!("  {} holders", Rc::strong_count(&tally));
    }

    println!("functions that own nothing can be used again and again");
    {
        let _lamp = light("rudder");
        let triple = |x: i32| x * 3;
        println!("  {} {}", call_twice(triple, 2), call_twice(triple, 3));
        println!("  {} {}", apply(double, 4), apply(double, 5));
        let pair = (double as fn(i32) -> i32, 7);
        let (first, n) = pair;
        let (second, m) = pair;
        println!("  {} {}", first(n), second(m + 1));
        let ops: [fn(i32) -> i32; 2] = [double, double];
        let copy = ops;
        println!("  {} {}", ops[0](1), copy[1](2));
    }

    println!("a closure with a count of its own");
    {
        let mut total = 0;
        let mut add = move |n: i32| {
            total += n;
            total
        };
        println!("  {} {}", add(4), add(6));
        println!("  outside it is still {}", total);
        total += 1;
        println!("  and now {} here, {} there", total, add(0));
    }

    println!("one closure inside another");
    {
        let lamp = light("saloon");
        let outer = move || {
            let inner = move || lamp.glow();
            inner() + 1
        };
        println!("  made");
        println!("  {}", run_once(outer));
        println!("  done");
        let both = pair("tiller", "upper deck");
        let outer = move || {
            let inner = || both.left.glow();
            let n = inner();
            n + both.right.watts
        };
        println!("  {}", outer());
        drop(outer);
        println!("  the outer closure is gone");
    }

    println!("a clone of a closure has its own of everything");
    {
        let tally = Rc::new(Cell::new(3));
        let held = Rc::clone(&tally);
        let read = move || held.get() * 2;
        println!("  {} holders", Rc::strong_count(&tally));
        let again = read.clone();
        println!("  {} holders", Rc::strong_count(&tally));
        drop(read);
        println!("  {} from the one that is left, of {}", again(), Rc::strong_count(&tally));
        let pool = vec![again.clone(), again];
        println!("  {} holders", Rc::strong_count(&tally));
        let more = pool.clone();
        println!("  {} holders of {} closures", Rc::strong_count(&tally), pool.len() + more.len());
        drop(pool);
        println!("  {} holders, and {}", Rc::strong_count(&tally), more[1]());
        // each carries its own count along
        let held = Rc::clone(&tally);
        let mut total = 0;
        let mut step = move || {
            total += held.get();
            total
        };
        step();
        let mut fork = step.clone();
        println!("  {} {} {}", step(), fork(), fork());
        println!("  {} holders", Rc::strong_count(&tally));
        println!("  {}", both_ways(step));
        println!("  {} holders", Rc::strong_count(&tally));
        let lamp = light("riding light");
        let shine = move || lamp.glow();
        let also = shine.clone();
        println!("  {} and {}", shine(), also());
        // what was only borrowed is still only borrowed: no new lamp, no new holder of the watch
        let stern = light("stern light");
        let watch = Rc::new(stern.watts);
        let (seen, counted) = (&stern, &watch);
        let held = Rc::clone(&tally);
        let peek = move || (seen.glow() + **counted) as i32 + held.get();
        let twin = peek.clone();
        println!("  {} and {}", peek(), twin());
        println!("  {} hold the watch, {} the tally", Rc::strong_count(&watch), Rc::strong_count(&tally));
    }

    println!("given to the library");
    {
        let tally = Rc::new(Cell::new(10));
        let held = Rc::clone(&tally);
        let sum = Some(4).map(move |n| n + held.get());
        println!("  {:?} with {} holders", sum, Rc::strong_count(&tally));
        let held = Rc::clone(&tally);
        let nothing: Option<i32> = None;
        let fallback = nothing.unwrap_or_else(move || held.get());
        println!("  {} with {} holders", fallback, Rc::strong_count(&tally));
        // one that the library keeps for later still has what it took when later comes
        let held = Rc::clone(&tally);
        let lifted = [1, 2, 3].iter().map(move |n| n + held.get());
        println!("  not yet asked for");
        let sums: Vec<i32> = lifted.collect();
        println!("  {:?}", sums);
    }

    println!("a part and the whole");
    {
        // it looks at the whole and uses up a part: so it has to own the whole
        let lamps = pair("binnacle", "chartroom");
        let spend = || {
            let glow = brightness(&lamps);
            let gone = lamps.left;
            glow + gone.watts
        };
        println!("  made");
        drop(spend);
        println!("  never called");
        // given the whole, it has no need of a part besides
        let lamps = pair("fog signal", "storm signal");
        let shine = move || brightness(&lamps) + lamps.right.glow();
        println!("  {}", shine());
        let again = shine.clone();
        println!("  {}", again());
        drop(shine);
        println!("  the first is gone");
    }

    println!("a closure kept by another");
    {
        let lit = relay(light("wheelhouse"));
        println!("  {}", lit());
        let last = hand_on(light("lazarette"));
        println!("  handed on");
        println!("  {}", last());
        let tally = Rc::new(Cell::new(1));
        let held = Rc::clone(&tally);
        let read = move || held.get();
        let twice = move || read() * 2;
        println!("  {} with {} holders", twice(), Rc::strong_count(&tally));
        let thrice = twice.clone();
        println!("  {} with {} holders", thrice() + twice(), Rc::strong_count(&tally));
        drop(twice);
        println!("  {} holders", Rc::strong_count(&tally));
        // a pair that it counts in goes with each clone, as what it owns does
        let held = Rc::clone(&tally);
        let mut steps = (0, 10);
        let mut step = move || advance(&mut steps, held.get());
        step();
        let mut fork = step.clone();
        println!("  {} {} {}", step(), fork(), fork());
        println!("  {} holders", Rc::strong_count(&tally));
    }

    println!("moved to a place that outlasts the one it was made in");
    {
        let kept: Box<dyn Fn() -> u32>;
        let mut rack = Vec::new();
        let mut slot = None;
        let mut fine: Result<_, u8> = Err(0);
        let mut wrong: Result<u8, _> = Ok(0);
        println!("  {} {} {}", slot.is_some(), fine.is_ok(), wrong.is_err());
        {
            let made = keeper(light("riding light"));
            kept = Box::new(made);
            let both = (keeper(light("port light")), keeper(light("starboard light")));
            rack.push(both);
            let maybe = Some(keeper(light("stern light")));
            slot = maybe;
            let good = Ok(keeper(light("masthead light")));
            fine = good;
            let bad = Err(keeper(light("deck light")));
            wrong = bad;
            println!("  all of them are made");
        }
        println!("  and all of them are kept");
        println!("  {} {}", kept(), (rack[0].0)() + (rack[0].1)());
        let glow = match &slot {
            Some(lamp) => lamp(),
            None => 0,
        };
        let more = match (&fine, &wrong) {
            (Ok(one), Err(other)) => one() + other(),
            _ => 0,
        };
        println!("  {} {}", glow, more);
    }

    println!("lent where one is wanted to keep");
    {
        let lamp = light("binnacle");
        let oil = Rc::new(String::from("colza"));
        let held = Rc::clone(&oil);
        let lit = move || {
            let spare = &lamp;
            spare.glow() + held.len() as u32
        };
        println!("  {}", shown(&lit));
        println!("  {} hold the oil", Rc::strong_count(&oil));
        println!("  {}", hold(&lit));
        println!("  {}", passed_along(&lit));
        println!("  {} hold the oil", Rc::strong_count(&oil));
        println!("  {}", shown(lit));
        println!("  {} holds the oil", Rc::strong_count(&oil));
    }

    println!("lent by `&mut`, to one that changes it");
    {
        let lamp = light("masthead");
        let oil = Rc::new(String::from("whale"));
        let held = Rc::clone(&oil);
        let mut turns = 0;
        let mut wind = move || {
            turns += 1;
            lamp.glow() * turns + held.len() as u32
        };
        println!("  {}", wound(&mut wind));
        println!("  {} hold the oil", Rc::strong_count(&oil));
        println!("  {}", wound(&mut wind));
        println!("  {}", wind());
        println!("  {} hold the oil", Rc::strong_count(&oil));
        println!("  {}", wound(wind));
        println!("  {} holds the oil", Rc::strong_count(&oil));
    }
    println!("done");
}
