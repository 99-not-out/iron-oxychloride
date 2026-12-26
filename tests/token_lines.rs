// stringify! breaks what it says into lines once it is longer than a line
// may be, as rustc's printer does: where it can, between whole trees, and
// what is in curly brackets all at once or not at all.

fn main() {
    // one long row of words: broken wherever the next word will not fit
    println!("[{}]", stringify!(escapement mainspring barrel arbor pallet fork jewel pivot bridge cock plate train wheel pinion ratchet click crown stem dial hands));
    // of commas
    println!("[{}]", stringify!(escapement, mainspring, barrel, arbor, pallet, fork, jewel, pivot, bridge, cock, plate, train, wheel, pinion));
    // a round bracket is no place to break before; inside one is
    println!("[{}]", stringify!(assemble(escapement, mainspring, barrel, arbor, pallet, fork, jewel, pivot, bridge, cock, plate, train, wheel)));
    println!("[{}]", stringify!(first second third assemble(escapement, mainspring, barrel, arbor, pallet, fork, jewel, pivot, bridge, cock) fourth fifth sixth seventh eighth));
    // what is in curly brackets
    println!("[{}]", stringify!(fn regulate(rate: i32) -> i32 { let drift = rate - 18000; let gain = drift * 86400 / 18000; if gain > 0 { gain } else { -gain } }));
    println!("[{}]", stringify!(short { one two } then { escapement mainspring barrel arbor pallet fork jewel pivot bridge cock plate train wheel pinion ratchet } after));
    println!("[{}]", stringify!(tight {escapement mainspring barrel arbor pallet fork jewel pivot bridge cock plate train wheel pinion ratchet click} after));
    println!("[{}]", stringify!(nested { outer { inner { escapement mainspring barrel arbor pallet fork jewel pivot bridge cock plate train wheel } } } after that));
    println!("[{}]", stringify!([escapement, mainspring, barrel], [arbor, pallet, fork, jewel], [pivot, bridge, cock, plate, train], [wheel, pinion]));
    println!("[{}]", stringify!(match beat { 0 => "stopped", 1 => "slow", 2 => "true", _ => "fast" }, match strike { 0 => "silent", _ => "loud" }));
    // a word too long for any line is left on one
    println!("[{}]", stringify!(a "the going train carries the power of the mainspring to the escapement, wheel by wheel" b c));
    println!("[{}]", stringify!(exactly_seventy_eight_columns_of_tokens_and_not_one_column_more_than_that aa b));
    println!("[{}]", stringify!(exactly_seventy_eight_columns_of_tokens_and_not_one_column_more_than_that aa bb));
    println!("[{}]", stringify!("señal de las once y media" "señal de las doce menos cuarto" "señal de las doce" fin));
}
