// What stringify! and concat! make of the tokens they are given: a string
// that says them again, close together where they were written close together.

fn main() {
    // as written, but for how much room there was
    println!("[{}]", stringify!(beat+rate));
    println!("[{}]", stringify!(beat + rate));
    println!("[{}]", stringify!(beat   +
        rate   -   drift));
    println!("[{}]", stringify!(wound /* by hand */ daily // or nearly
        still));

    // a comma, a semicolon and a full stop are never pushed away from a word
    println!("[{}]", stringify!(arbor , pallet ; fork . pin));
    println!("[{}]", stringify!(train . wheel ( 3 ) . teeth [ 0 ] . count));
    println!("[{}]", stringify!(+ , - ; = .));

    // what is in round or square brackets is pulled in; in curly ones it is as written
    println!("[{}]", stringify!(dial( 12 , 60 ) plate[ 7 ] cock{ 2 } cock{2} cock { }));
    println!("[{}]", stringify!(( ) [ ] { } (()) [[ ]] {{ }}));
    println!("[{}]", stringify!(strike (1) if (late) fn (u8) set ! (x) if ! (y) #[oiled] # [dry]));

    // every kind of token says itself as it was written
    println!("[{}]", stringify!(0x1F 1_000u16 2.50 1e3 'k' '\n' "main\tspring" r"raw\n" b"bytes" b'x' 'beat));
    println!("[{}]", stringify!(a::b -> c => d ..= e .. f ... g << h >>= i && j || k != l));
    println!("[{}]", stringify!(&mut self, *jewel, -3, - 3, !stopped, 'outer: loop { break 'outer; }));
    println!("[{}]", stringify!());
    println!("[{}]", stringify!(  lone  ));

    // concat! joins what its literals say
    println!("[{}]", concat!("escape", "ment"));
    println!("[{}]", concat!("jewels: ", 17, ", beats: ", 2.5, ' ', true, -4, 'x', 1_0u8, 3.50f32));
    println!("[{}]", concat!());
    println!("[{}]", concat!("wound", ));
    println!("[{}]", concat!(stringify!(rate + 1), " = ", stringify!(tick), concat!("!", "?")));
    let shown: &'static str = concat!("a", 1);
    println!("[{}] {}", shown, stringify!(shown).len());
}
