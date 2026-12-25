// A thread may outlive the function that starts it: so a closure that is
// given to `thread::spawn` cannot borrow what the function owns.

use std::thread;

fn reads_a_local() {
    let tides = vec![3, 5, 4];
    let watcher = thread::spawn(|| {
        println!("high water at {:?}", tides);
    });
    watcher.join().unwrap();
}

fn changes_a_local() {
    let mut crossings = 0;
    let ferry = thread::spawn(|| crossings += 1);
    ferry.join().unwrap();
    println!("{crossings}");
}

fn borrows_two() {
    let pier = String::from("east");
    let mut tickets = 12;
    thread::spawn(|| {
        tickets -= 1;
        println!("{pier}: {tickets} left");
    })
    .join()
    .unwrap();
}

fn borrows_what_is_copied() {
    let knots = 9;
    let flag = 'q';
    let lookout = thread::spawn(|| println!("{knots} {flag}"));
    lookout.join().unwrap();
}

fn borrows_a_parameter(deck: Vec<String>) {
    thread::spawn(|| println!("{} on deck", deck.len())).join().unwrap();
}

fn by_a_builder() {
    let bell = String::from("two bells");
    let ringer = thread::Builder::new().name("ringer".to_string()).spawn(|| println!("{bell}"));
    ringer.unwrap().join().unwrap();
}

fn holds_a_reference() {
    let chart = vec![1, 2, 3];
    let first = &chart[0];
    let reader = thread::spawn(move || println!("{first}"));
    reader.join().unwrap();
}

fn holds_a_slice() {
    let log = String::from("calm, then squalls");
    let start = &log[..4];
    thread::spawn(move || println!("{start}")).join().unwrap();
}

fn in_a_loop() {
    let hold = vec![String::from("wool"), String::from("slate")];
    let mut hands = Vec::new();
    for bale in &hold {
        hands.push(thread::spawn(move || println!("{bale}")));
    }
    for hand in hands {
        hand.join().unwrap();
    }
}

// A thread that is started in a closure cannot borrow, through the closure,
// what the function around it owns.

fn through_a_closure() {
    let soundings = vec![7, 9];
    let sound = || {
        thread::spawn(|| println!("{:?}", soundings));
    };
    sound();
}

fn a_reference_through_a_closure() {
    let buoys = vec![String::from("red"), String::from("green")];
    let mark = || {
        let nearest = &buoys[0];
        thread::spawn(move || println!("{nearest}"));
    };
    mark();
}

fn in_a_map() {
    let berths = vec![2, 4, 6];
    let crews: Vec<_> = (0..3).map(|n| thread::spawn(|| println!("{}", berths[n]))).collect();
    for crew in crews {
        crew.join().unwrap();
    }
}

fn the_closure_around_owns_it() {
    let anchor = String::from("kedge");
    let weigh = move || {
        thread::spawn(|| println!("{anchor}"));
    };
    weigh();
}

fn changed_through_a_closure() {
    let mut fathoms = 0;
    let mut cast = || {
        thread::spawn(|| fathoms += 1);
    };
    cast();
    println!("{fathoms}");
}

// However much the thread borrows of what the closure around it owns, that
// is said once.
fn the_closure_around_owns_two() {
    let side = String::from("larboard");
    let lamp = String::from("red");
    let hoist = move || {
        thread::spawn(|| println!("{side}: {lamp}"));
    };
    hoist();
}

// What was made for the occasion is gone at the end of the line it is made on.
fn a_reference_to_what_is_gone() {
    let first: &u8 = &vec![3u8, 1][0];
    thread::spawn(move || println!("{first}"));
}

fn made_where_the_thread_is_started() {
    thread::spawn({
        let hail: &str = String::from("ahoy").as_str();
        move || println!("{hail}")
    });
}

// These are all as Rust wants them.

fn moves_it_in() {
    let tides = vec![3, 5, 4];
    thread::spawn(move || println!("{:?}", tides)).join().unwrap();
}

fn borrows_in_a_scope() {
    let tides = vec![3, 5, 4];
    let mut highest = 0;
    thread::scope(|s| {
        s.spawn(|| highest = *tides.iter().max().unwrap());
    });
    println!("{highest}");
}

fn names_what_lasts() {
    static HARBOUR: &str = "Stromness";
    let label: &'static str = "ferry";
    thread::spawn(|| println!("{HARBOUR}")).join().unwrap();
    thread::spawn(move || println!("{label}")).join().unwrap();
}

fn clones_first() {
    let pier = String::from("west");
    let mut hands = Vec::new();
    for n in 0..2 {
        let pier = pier.clone();
        hands.push(thread::spawn(move || println!("{pier} {n}")));
    }
    for hand in hands {
        hand.join().unwrap();
    }
    println!("{pier}");
}

fn main() {
    reads_a_local();
    changes_a_local();
    borrows_two();
    borrows_what_is_copied();
    borrows_a_parameter(vec![String::from("mate")]);
    by_a_builder();
    holds_a_reference();
    holds_a_slice();
    in_a_loop();
    through_a_closure();
    a_reference_through_a_closure();
    in_a_map();
    the_closure_around_owns_it();
    changed_through_a_closure();
    the_closure_around_owns_two();
    a_reference_to_what_is_gone();
    made_where_the_thread_is_started();
    moves_it_in();
    borrows_in_a_scope();
    names_what_lasts();
    clones_first();
}
