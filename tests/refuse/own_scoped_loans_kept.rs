// What a thread of a scope is given, the thread keeps until the scope is
// over: and that is not before the closure that starts the threads has been
// left. So what one thread was lent to change, nothing else in that closure
// may touch; and what the closure owns itself, no thread may borrow.

use std::thread;
use std::thread::Scope;

struct Quay {
    berths: Vec<u32>,
    cranes: Vec<u32>,
}

// Two threads that are both to change one tally.
fn two_that_write() {
    let mut landed = 0u32;
    thread::scope(|s| {
        s.spawn(|| landed += 40);
        s.spawn(|| landed += 2);
    });
    println!("{landed}");
}

// One changes it, and another reads it.
fn one_writes_and_one_reads() {
    let mut manifest = vec![String::from("salt")];
    thread::scope(|s| {
        s.spawn(|| manifest.push(String::from("hemp")));
        s.spawn(|| println!("{}", manifest.len()));
    });
}

// The closure that starts the thread reads what the thread may be changing.
fn read_beside_the_thread() {
    let mut manifest = vec![String::from("salt")];
    thread::scope(|s| {
        s.spawn(|| manifest.push(String::from("hemp")));
        println!("{}", manifest.len());
    });
}

// Waiting for the thread does not give it back: the scope is not over yet.
fn changed_when_the_thread_is_done() {
    let mut depths = vec![4u32, 7];
    thread::scope(|s| {
        let sounder = s.spawn(|| depths.len());
        let found = sounder.join().unwrap();
        depths.push(found as u32);
    });
    println!("{depths:?}");
}

// Every turn of the loop lends the one vector again.
fn lent_again_each_turn() {
    let mut marks = vec![0u8];
    thread::scope(|s| {
        for _ in 0..3 {
            s.spawn(|| marks.push(1));
        }
    });
    println!("{marks:?}");
}

// And it is lent in a turn in which no thread is started, too.
fn lent_in_some_turns() {
    let mut marks = vec![0u8];
    thread::scope(|s| {
        for turn in 0..4 {
            if turn % 2 == 0 {
                s.spawn(|| marks.push(1));
            }
        }
    });
    println!("{marks:?}");
}

// A part was lent, and then the whole is read.
fn the_whole_after_a_part() {
    let mut quay = Quay { berths: vec![1], cranes: vec![] };
    thread::scope(|s| {
        s.spawn(|| quay.berths.push(2));
        quay.cranes.push(9);
        let all = &quay;
        println!("{}", all.cranes.len());
    });
}

// A reference that was given to a thread in one arm is still a loan in the
// other: the loan is wherever the code can get to from where it was made.
fn in_the_other_arm(calm: bool) {
    let mut swell = vec![2u8];
    thread::scope(|s| {
        let seen = &swell;
        if calm {
            s.spawn(move || println!("{}", seen.len()));
        } else {
            swell.push(5);
        }
    });
}

// What is made inside the scope is gone before the scope is over.
fn made_in_the_scope() {
    thread::scope(|s| {
        let chart = vec![1u8, 2];
        s.spawn(|| println!("{}", chart.len()));
    });
}

// A number is no different: a closure borrows it unless it is `move`.
fn a_number_made_in_the_scope() {
    let soundings = vec![3u32, 9, 4];
    thread::scope(|s| {
        let half = soundings.len() / 2;
        s.spawn(|| println!("{:?}", &soundings[..half]));
    });
}

// Nor is a reference that is handed on as it is: it is the variable that
// the closure borrows.
fn a_reference_made_in_the_scope() {
    let rows = vec![vec![1u8, 2], vec![3]];
    thread::scope(|s| {
        let row = &rows[0];
        s.spawn(|| {
            let mut total = 0;
            for cell in row {
                total += cell;
            }
            println!("{total}");
        });
    });
}

// What is in a Box of the scope is the scope's as well.
fn in_a_box_of_the_scope() {
    thread::scope(|s| {
        let ballast = Box::new(12u32);
        s.spawn(|| println!("{}", *ballast + 1));
    });
}

// Moved in, a reference to something of the scope is no better.
fn a_reference_moved_in() {
    let names = vec![String::from("Mab"), String::from("Tern")];
    thread::scope(|s| {
        let copy = names.clone();
        let first = &copy[0];
        s.spawn(move || println!("{first}"));
    });
}

// Nor is one that a function made the closure with.
fn hail<'a>(name: &'a String) -> impl FnOnce() -> usize + Send + 'a {
    move || name.len()
}

fn lent_through_a_function() {
    thread::scope(|s| {
        let name = String::from("Skua");
        s.spawn(hail(&name));
    });
}

// And what is in no variable is gone when the line is over.
fn in_no_variable() {
    thread::scope(|s| {
        s.spawn(hail(&String::from("Auk")));
    });
}

// The same, of a thread that is not of any scope.
fn in_no_variable_and_for_good() {
    let caller = thread::spawn(hail(&String::from("Gannet")));
    caller.join().unwrap();
}

// A function that is lent the scope cannot lend its own argument either.
fn a_helper<'scope>(s: &'scope Scope<'scope, '_>, count: u32) {
    s.spawn(|| println!("{count}"));
}

// Nor can a closure that is called for each item lend the item's variable.
fn what_a_closure_was_given() {
    let loads = vec![5u32, 8];
    thread::scope(|s| {
        let hands: Vec<_> = loads.iter().map(|load| s.spawn(|| load * 2)).collect();
        for hand in hands {
            println!("{}", hand.join().unwrap());
        }
    });
}

fn main() {
    two_that_write();
    one_writes_and_one_reads();
    read_beside_the_thread();
    changed_when_the_thread_is_done();
    lent_again_each_turn();
    lent_in_some_turns();
    the_whole_after_a_part();
    in_the_other_arm(true);
    made_in_the_scope();
    a_number_made_in_the_scope();
    a_reference_made_in_the_scope();
    in_a_box_of_the_scope();
    a_reference_moved_in();
    lent_through_a_function();
    in_no_variable();
    in_no_variable_and_for_good();
    thread::scope(|s| a_helper(s, 3));
    what_a_closure_was_given();
}
