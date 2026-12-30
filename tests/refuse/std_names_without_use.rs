// What the standard library has, named with no `use` and by no path: each
// in a place of its own where a name is looked up. Only what the prelude has
// is in sight, and of the rest rustc says that it cannot find it.

struct Peg(u8);

fn called_on_a_type() -> usize {
    let stock = HashMap::<u8, u8>::new();
    stock.len()
}

fn called_on_a_struct() -> u64 {
    Duration::from_secs(3).as_secs()
}

fn called_on_a_pointer() -> u8 {
    *Rc::new(4)
}

fn called_by_a_module() {
    let (mut a, mut b) = (1, 2);
    mem::swap(&mut a, &mut b);
}

fn called_by_its_name() {
    let (mut a, mut b) = (1, 2);
    swap(&mut a, &mut b);
}

fn least() -> u8 {
    min(3, 4)
}

fn a_variant() -> bool {
    1.cmp(&2) == Ordering::Less
}

fn a_variant_alone() -> bool {
    1.cmp(&2) == Less
}

fn a_constant() -> f64 {
    PI * 2.0
}

fn a_constant_of_a_module() -> f64 {
    consts::PI
}

fn a_type_named(stock: HashMap<u8, u8>) -> usize {
    stock.len()
}

fn a_type_returned() -> Option<Duration> {
    None
}

fn a_type_inside(pegs: Vec<Rc<u8>>) -> usize {
    pegs.len()
}

fn a_type_by_a_module(line: &fmt::Arguments) -> bool {
    line.as_str().is_some()
}

fn a_type_in_a_let() -> usize {
    let pegs: VecDeque<u8> = Default::default();
    pegs.len()
}

fn a_type_in_a_cast_of_a_closure() -> usize {
    let count = |pegs: &BTreeSet<u8>| pegs.len();
    count(&Default::default())
}

fn a_pattern(order: bool) -> u8 {
    match 1.cmp(&2) {
        Ordering::Less => 1,
        _ => order as u8,
    }
}

fn a_struct_written_out() -> usize {
    let span = Range { start: 1usize, end: 4 };
    span.end
}

fn a_bound<T: Display>(shown: T) -> String {
    shown.to_string()
}

fn a_bound_after_where<T>(kept: T) -> T
where
    T: Hash,
{
    kept
}

fn a_bound_of_an_argument(shown: impl Debug) -> String {
    format!("{shown:?}")
}

fn a_trait_object(shown: &dyn Error) -> String {
    shown.to_string()
}

fn a_trait_object_boxed() -> Option<Box<dyn Any>> {
    None
}

impl FromStr for Peg {
    type Err = ();
    fn from_str(text: &str) -> Result<Peg, ()> {
        Ok(Peg(text.len() as u8))
    }
}

impl Display for Peg {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "{}", self.0)
    }
}

trait Hung: Borrow<u8> {}

fn a_trait_function(peg: &Peg, f: &mut std::fmt::Formatter) -> std::fmt::Result {
    Debug::fmt(&peg.0, f)
}

fn a_trait_function_of_an_operator() -> u8 {
    Add::add(1, 2)
}

fn a_trait_in_a_qualified_path() -> u8 {
    <u8 as FromStr>::from_str("3").unwrap()
}

fn a_function_handed_over(pegs: Vec<u8>) -> usize {
    pegs.into_iter().map(Rc::new).count()
}

fn a_function_of_a_module_handed_over(pegs: Vec<u8>) -> usize {
    pegs.into_iter().map(Cell::new).count()
}

fn a_generic_argument() -> usize {
    Vec::<Arc<u8>>::new().len()
}

fn an_associated_constant() -> u32 {
    Duration::MAX.subsec_nanos()
}

fn a_path_as_a_value() -> usize {
    let make = String::new;
    let lock = Mutex::new;
    make().len() + lock(1).into_inner().unwrap()
}

static BELL: AtomicUsize = AtomicUsize::new(0);

const SPAN: Duration = Duration::from_secs(1);

struct Shelf {
    pegs: BTreeMap<u8, Peg>,
}

enum Held {
    Loose(PathBuf),
}

type Pegs = HashSet<u8>;

fn main() {}
