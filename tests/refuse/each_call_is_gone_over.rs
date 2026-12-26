// What is found in what a macro wrote when the program is gone over for
// what it moves, and for what it borrows, is found once for each call of
// the macro as well: see each_call_is_said.rs.

macro_rules! smelted {
    ($ore:expr) => {{
        let slag = String::from($ore);
        let poured = slag;
        slag.len() + poured.len()
    }};
}

fn bloom() -> usize {
    smelted!("iron")
}

fn pig() -> usize {
    smelted!("lead")
}

macro_rules! quenched {
    ($heat:expr) => {{
        let mut bath = vec![$heat];
        let first = &bath[0];
        bath.push(1);
        *first
    }};
}

fn dipped() -> u32 {
    quenched!(7)
}

fn dipped_twice() -> u32 {
    quenched!(9)
}

fn main() {
    println!("{} {} {} {}", bloom(), pig(), dipped(), dipped_twice());
}
