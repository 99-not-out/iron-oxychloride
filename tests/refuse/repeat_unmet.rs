// `[x; n]` is n copies of x, and takes Copy of it where n is more than one:
// unless x names a constant, which is worked out again for each. `vec![x; n]`
// is clones of x, however many, and x is what a function is given.

#[derive(Clone, Debug)]
struct Slate(u8);

struct Pebble;

const BLANK: Pebble = Pebble;
const ROWS: usize = 4;

struct Shelf;

impl Shelf {
    const EMPTY: Vec<u8> = Vec::new();
}

fn copies() {
    let _slabs = [Slate(1); 3];
    let _names = [String::new(); 2];
    let _heaps = [vec![1u8]; 2];
    let _sum = [Pebble; 1 + 1];
}

// of what holds one, the reason is what it holds
fn copies_of_what_holds_one() {
    let _spare: [Option<String>; 3] = [None; 3];
    let _held = [Some(Slate(1)); 2];
}

fn copies_by_a_named_length() {
    let _rows = [Slate(1); ROWS];
}

fn copies_of_a_pair() {
    let _pairs = [(1u8, Slate(2)); 2];
}

fn copies_of_a_row() {
    let _nested = [[Slate(1)]; 2];
}

// one of it, or none, or a constant: nothing is copied
fn no_copies() {
    let _blank = [BLANK; 3];
    let _shelves = [Shelf::EMPTY; ROWS];
    let _one = [Pebble; 1];
    let _none = [Pebble; 0];
    const ONE: usize = 1;
    let _named = [Pebble; ONE];
    let _worked_out = [Pebble; ROWS - 3];
    let pebble = Pebble;
    let _moved = [pebble; 1];
    let _unmade = [Vec::<u8>::new(); 0];
    let _floats = [1.5f32; 2];
    let _units = [(); 5];
    let _texts = [""; 2];
    let _lent = [&Pebble; 2];
}

fn clones() {
    let _heap = vec![Pebble; 2];
    let _pairs = vec![(Pebble, 1u8); 2];
    let _rows = vec![Vec::<Pebble>::new(); 2];
    let _held = vec![Some(Pebble); 2];
    let _none = vec![Pebble; 0];
}

fn cloned<T: Clone>(it: T) -> Vec<T> {
    vec![it; 2]
}

fn main() {
    copies();
    copies_of_what_holds_one();
    copies_by_a_named_length();
    copies_of_a_pair();
    copies_of_a_row();
    no_copies();
    clones();
    let _both = cloned(Slate(1));
    let _floats = vec![1.5f32; 2];
}
