// More of what the standard library has, named where it is not in sight: a
// `use` is of the module that it is written in, and of no module inside
// that one or around it; and a name is looked up in whatever kind of type it
// is written in.

use std::cmp::Ordering;
use std::collections::HashMap;
use std::time::Duration;

fn in_sight(stock: &HashMap<u8, Duration>) -> bool {
    stock.len().cmp(&1) == Ordering::Less
}

mod shed {
    pub fn a_type_of_the_module_around(stock: &HashMap<u8, u8>) -> usize {
        stock.len()
    }

    pub fn a_function_of_a_type_of_the_module_around() -> u64 {
        Duration::from_secs(2).as_secs()
    }

    pub fn a_variant_of_the_module_around(turn: usize) -> bool {
        turn.cmp(&1) == Ordering::Less
    }

    pub mod loft {
        use std::rc::Rc;

        pub fn held() -> Rc<u8> {
            Rc::new(1)
        }
    }

    pub fn a_type_of_the_module_inside() -> Rc<u8> {
        loft::held()
    }
}

fn in_a_block() -> u64 {
    {
        use std::time::Instant;
        let _then = Instant::now();
    }
    Instant::now().elapsed().as_secs()
}

fn in_a_row() -> usize {
    let spans: [Instant; 0] = [];
    spans.len()
}

fn in_a_tuple(pair: (Arc<u8>, u8)) -> u8 {
    pair.1
}

fn in_a_reference(way: &Path) -> bool {
    way.exists()
}

fn in_a_function_type(turn: fn(Instant) -> u8) -> u8 {
    turn as usize as u8
}

fn in_a_closure_type(turn: &dyn Fn(SystemTime) -> u8) -> usize {
    std::mem::size_of_val(turn)
}

fn in_what_an_iterator_gives(row: impl Iterator<Item = PathBuf>) -> usize {
    row.count()
}

fn in_a_turbofish() -> usize {
    Vec::<OsString>::new().len()
}

fn in_a_turbofish_of_a_method(row: Vec<u8>) -> usize {
    row.into_iter().collect::<BTreeSet<u8>>().len()
}

fn in_a_bound_on_a_type<T>(kept: T) -> T
where
    Cell<T>: Sized,
{
    kept
}

fn in_an_if_let(turn: usize) -> u8 {
    if let Greater = turn.cmp(&1) {
        return 1;
    }
    0
}

fn in_a_tuple_pattern(found: Option<u8>) -> u8 {
    match found {
        Occupied(slot) => slot,
        _ => 0,
    }
}

fn a_function_of_iter() -> usize {
    once(1).count()
}

fn a_function_of_iter_twice() -> usize {
    zip([1], [2]).count()
}

fn a_function_of_process() {
    exit(2)
}

fn a_function_of_a_module_not_in_sight() -> bool {
    io::stdin().lines().next().is_some()
}

fn a_function_of_thread() {
    thread::yield_now();
}

fn a_function_of_fs() -> bool {
    File::open("nowhere").is_ok()
}

fn a_method_by_its_type(stock: &mut HashSet<u8>) -> bool {
    HashSet::insert(stock, 3)
}

fn a_clone_by_its_type(held: &u8) -> u8 {
    let kept = std::sync::Arc::new(*held);
    *Arc::clone(&kept)
}

fn a_constant_of_atomic() -> usize {
    BELL.load(SeqCst)
}

static BELL: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

struct Shelf<T = RefCell<u8>> {
    held: T,
}

impl From<Rc<u8>> for Shelf<u8> {
    fn from(held: Rc<u8>) -> Shelf<u8> {
        Shelf { held: *held }
    }
}

trait Lent {
    type Kept: Borrow<str>;
}

trait Spanned {
    fn spans(&self) -> Vec<Range<usize>>;
}

trait Timed {
    const SPAN: Duration;
    const LAPSE: Instant;
}

fn main() {}
