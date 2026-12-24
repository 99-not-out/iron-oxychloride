// A `&mut` to a closure is itself something to call: `&mut f` goes where an `impl FnMut`
// is wanted, and the closure is still the caller's afterwards.
fn twice(mut action: impl FnMut()) {
    action();
    action();
}

fn feed<F: FnMut(u32) -> u32>(mut step: F, start: u32, times: usize) -> u32 {
    let mut value = start;
    for _ in 0..times {
        value = step(value);
    }
    value
}

fn each_word(text: &str, mut visit: impl FnMut(&str)) {
    for word in text.split_whitespace() {
        visit(word);
    }
}

fn pour(mut sink: impl FnMut(i32) -> bool, items: &[i32]) -> usize {
    let mut taken = 0;
    for &item in items {
        if !sink(item) {
            break;
        }
        taken += 1;
    }
    taken
}

fn once_only(action: impl FnOnce() -> usize) -> usize {
    action()
}

fn halve(n: u32) -> u32 {
    n / 2
}

fn main() {
    // lent twice: the count carries on from where the first call left it
    let mut rings = 0;
    let mut ring = || rings += 1;
    twice(&mut ring);
    twice(&mut ring);
    ring();
    println!("{}", rings);

    // a closure that keeps something of its own
    let mut total = 0;
    let mut add = move |n: u32| {
        total += n;
        total
    };
    println!("{}", feed(&mut add, 1, 3));
    println!("{}", feed(&mut add, 10, 1));
    println!("{} {}", add(100), total);

    // one that gathers into a Vec, lent to two callers in turn
    let mut seen: Vec<String> = Vec::new();
    let mut gather = |word: &str| seen.push(word.to_uppercase());
    each_word("heave ho", &mut gather);
    each_word("and up she rises", &mut gather);
    println!("{:?}", seen);

    // and one that says when it has had enough
    let mut hold = Vec::new();
    let mut load = |item: i32| {
        if hold.len() < 3 {
            hold.push(item);
            true
        } else {
            false
        }
    };
    let first = pour(&mut load, &[1, 2]);
    let second = pour(&mut load, &[3, 4, 5]);
    println!("{} {} {:?}", first, second, hold);

    // a `&mut` that is in a variable, lent again and then handed over
    let mut echoes = Vec::new();
    let mut echo = |text: &str| echoes.push(text.len());
    let by_ref = &mut echo;
    each_word("a bc", &mut *by_ref);
    each_word("def", by_ref);
    println!("{:?}", echoes);

    // a named function behind one, and a `&mut` where calling once is all that is asked
    let mut halving = halve;
    println!("{}", feed(&mut halving, 64, 3));
    let mut visits = 0;
    let mut visit = || {
        visits += 1;
        visits
    };
    println!("{} {}", once_only(&mut visit), once_only(&mut visit));

    // the adaptors of an iterator take their closures the same way
    let mut calls = 0;
    let mut counted = |n: &i32| {
        calls += 1;
        n % 2 == 0
    };
    let evens: Vec<i32> = [1, 2, 3, 4].into_iter().filter(&mut counted).collect();
    let more = [6, 7].into_iter().filter(&mut counted).count();
    println!("{:?} {} {}", evens, more, calls);
}
