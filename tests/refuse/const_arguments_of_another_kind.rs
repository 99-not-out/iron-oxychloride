// What a const parameter is given is a value, of the parameter's type; and
// what a type parameter is given is a type.

const SHELVES: usize = 3;
const FLOORS: u8 = 2;

struct Rack<const SLOTS: usize>;
struct Tray<T>(Vec<T>);
struct Flag<const UP: bool>;

trait Holds<const SLOTS: usize> {
    fn slots(&self) -> usize {
        SLOTS
    }
}

impl<const SLOTS: usize> Holds<SLOTS> for Rack<SLOTS> {}

fn zeros<const N: usize>() -> [u8; N] {
    [0; N]
}

fn half<const N: u8>() -> u8 {
    N / 2
}

fn a_type_for_a_number() -> usize {
    zeros::<u8>().len()
}

fn a_number_for_a_type() -> usize {
    let tray: Tray<4> = Tray(Vec::new());
    tray.0.len()
}

fn a_constant_for_a_type() -> usize {
    let tray: Tray<SHELVES> = Tray(Vec::new());
    tray.0.len()
}

fn a_type_for_the_slots() {
    let _rack: Rack<String> = Rack;
}

fn a_type_for_the_slots_of_a_path() {
    let _rack = Rack::<String>;
}

fn a_parameter_for_a_type<const N: usize>() -> usize {
    let tray: Tray<N> = Tray(Vec::new());
    tray.0.len()
}

fn a_type_parameter_for_the_slots<T>() {
    let _rack: Rack<T> = Rack;
}

fn a_type_for_the_traits_slots(rack: &Rack<3>) -> usize {
    <Rack<3> as Holds<u8>>::slots(rack)
}

fn a_truth_for_a_number() -> u8 {
    half::<true>()
}

fn a_number_for_a_truth() {
    let _flag = Flag::<1>;
}

fn a_letter_for_a_number() -> usize {
    zeros::<'a'>().len()
}

fn a_constant_of_another_type() -> usize {
    zeros::<{ FLOORS }>().len()
}

fn a_length_of_another_type() -> usize {
    let row: [u8; FLOORS] = [1, 2];
    row.len()
}

fn as_a_type<const N: usize>() {
    let _n: N = 3;
}

fn main() {
    println!("{} {}", a_type_for_a_number(), a_number_for_a_type());
    println!("{}", a_constant_for_a_type());
    a_type_for_the_slots();
    a_type_for_the_slots_of_a_path();
    println!("{}", a_parameter_for_a_type::<3>());
    a_type_parameter_for_the_slots::<u8>();
    println!("{}", a_type_for_the_traits_slots(&Rack));
    println!("{}", a_truth_for_a_number());
    a_number_for_a_truth();
    println!("{}", a_letter_for_a_number());
    println!("{}", a_constant_of_another_type());
    println!("{}", a_length_of_another_type());
    as_a_type::<3>();
}
