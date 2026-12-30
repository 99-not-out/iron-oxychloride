// What a Vec, an array or a slice holds is compared with what the other one holds. Where
// nothing compares the two, that is said of them: where the operator is, and where the
// values are told apart by `<` it is said of the one on the right, which is to be what
// the one on the left is.

#[derive(PartialEq)]
struct Feet(u32);

#[derive(PartialEq)]
struct Yards(u32);

fn vecs(a: Vec<u8>, b: Vec<i64>) -> bool {
    a == b
}

fn slices(a: &[u8], b: &[i64]) -> bool {
    a[..] == b[..]
}

fn arrays(a: [u8; 2], b: [i64; 2]) -> bool {
    a != b
}

fn a_vec_and_an_array(a: Vec<u8>, b: [i64; 2]) -> bool {
    a == b
}

fn a_slice_and_an_array(a: [u8; 2], b: &[i64]) -> bool {
    b[..] == a
}

fn a_vec_and_what_is_written(a: Vec<u8>) -> bool {
    a == [1i64]
}

fn of_the_program(a: Vec<Feet>, b: Vec<Yards>) -> bool {
    a == b
}

fn of_the_program_in_arrays(a: [Feet; 1], b: [Yards; 1]) -> bool {
    a != b
}

fn asserted(a: [u8; 2], b: [i64; 2]) {
    assert_eq!(a, b);
}

fn asserted_apart(a: Vec<u8>, b: Vec<i64>) {
    assert_ne!(a, b);
}

fn arrays_in_order(a: [u8; 2], b: [i64; 2]) -> bool {
    a < b
}

fn vecs_in_order(a: Vec<u8>, b: Vec<i64>) -> bool {
    a >= b
}

// (and where the one on the right is written out there: it is what it is written to be,
// and not what the one on the left would have it be)
fn written_out(a: Vec<u8>) -> bool {
    a == vec![1i64]
}

fn an_array_written_out(a: [u8; 2]) -> bool {
    a == [1i64, 2]
}

fn of_the_program_written_out() -> bool {
    vec![Feet(1)] == vec![Yards(1)]
}

fn rows_of_rows(a: Vec<u8>, b: Vec<i64>) -> bool {
    vec![a] == vec![b]
}

fn rows_of_options() -> bool {
    vec![Some(1u8)] == vec![Some(1i64)]
}

fn main() {
    println!("{}", vecs(vec![1], vec![1]));
}
