// Each kind of thing that a macro can ask for, on an allotment.

use std::fmt::Debug;

// block: a whole `{ ... }`, run as often as it is written
macro_rules! both_ends {
    ($dig:block) => {{
        let near = $dig;
        let far = $dig;
        (near, far)
    }};
}

// expr: stays one expression, whatever it is put beside
macro_rules! halved {
    ($yield_:expr) => {
        $yield_ / 2
    };
}

// ident: a name, for a function, a field or a variable
macro_rules! bed {
    ($name:ident, $rows:expr) => {
        fn $name() -> u32 {
            $rows * 4
        }
    };
}

// item: anything that could stand at the top of a file
macro_rules! fenced {
    ($($plot:item)*) => {
        $($plot)*
    };
}

// lifetime
macro_rules! longer_row {
    ($season:lifetime) => {
        fn longer_row<$season>(one: &$season str, other: &$season str) -> &$season str {
            if one.len() >= other.len() {
                one
            } else {
                other
            }
        }
    };
}

// literal: a number, a string, a character, true or false, and a `-` in front
macro_rules! tagged {
    ($tag:literal) => {
        concat!("<", $tag, ">")
    };
}

macro_rules! below_zero {
    ($frost:literal) => {
        $frost < 0
    };
}

// meta: what stands inside `#[...]`
macro_rules! record {
    ($(#[$note:meta])* $name:ident { $($field:ident : $kind:ty),* $(,)? }) => {
        $(#[$note])*
        struct $name {
            $($field: $kind),*
        }
    };
}

// pat: a pattern, alternatives and all
macro_rules! sort_of {
    ($count:expr, $($shape:pat => $says:expr),+ $(,)?) => {
        match $count {
            $($shape => $says),+
        }
    };
}

// pat_param: a pattern with no `|` at the top, so that a `|` may follow it
macro_rules! one_of_two {
    ($value:expr, $one:pat_param | $other:pat_param) => {
        matches!($value, $one | $other)
    };
}

// path: the name of something, with the modules that it is in
macro_rules! through {
    ($tool:path, $($given:expr),*) => {
        $tool($($given),*)
    };
}

macro_rules! fresh {
    ($kind:path) => {{
        let made: $kind = Default::default();
        made
    }};
}

// stmt: one statement, without the `;` that ends it
macro_rules! in_turn {
    ($first:stmt; $second:stmt; $last:expr) => {{
        $first;
        $second;
        $last
    }};
}

// tt: one token, or everything inside one pair of brackets
macro_rules! how_many {
    () => { 0usize };
    ($one:tt $($more:tt)*) => { 1usize + how_many!($($more)*) };
}

macro_rules! said_again {
    ($($anything:tt)*) => {
        stringify!($($anything)*)
    };
}

// ty: a type
macro_rules! empty_row {
    ($kind:ty) => {
        Vec::<$kind>::new()
    };
}

macro_rules! room_for {
    ($kind:ty) => {
        std::mem::size_of::<$kind>()
    };
}

// vis: `pub`, `pub(crate)`, or nothing at all
macro_rules! shed {
    ($reach:vis struct $name:ident { $($field_reach:vis $field:ident : $kind:ty),* $(,)? }) => {
        #[derive(Debug)]
        $reach struct $name {
            $($field_reach $field: $kind),*
        }
    };
}

mod tools {
    pub fn longest(a: u32, b: u32) -> u32 {
        if a > b {
            a
        } else {
            b
        }
    }

    #[derive(Debug, Default)]
    pub struct Trug {
        pub held: u8,
    }
}

bed!(onions, 3);
bed!(leeks, 2 + 5);

fenced! {
    const PATHS: u32 = 3;

    #[derive(Debug, Clone, Copy, PartialEq)]
    enum Soil {
        Clay,
        Loam,
    }

    fn turned(soil: Soil) -> &'static str {
        match soil {
            Soil::Clay => "heavy going",
            Soil::Loam => "easy digging",
        }
    }
}

longer_row!('spring);

record! {
    #[derive(Debug, Clone, PartialEq)]
    Seed {
        name: String,
        days: u32,
    }
}

record!(Stake { height: f64 });

shed!(pub struct Shed { pub spades: u8, forks: u8, pub(crate) twine: String });
shed!(struct Lean { });

fn shown<T: Debug>(thing: T) -> String {
    format!("{:?}", thing)
}

// vis, where statements are: one that matched nothing leaves what comes
// after it a statement all the same, an item or an expression
macro_rules! staked {
    ($reach:vis, $($bean:tt)*) => { $reach $($bean)* };
}

// path: one that names a macro calls it, among the items of a module and
// among what an `impl` or a trait holds
macro_rules! sown {
    ($($seed:tt)*) => { $($seed)* };
}

macro_rules! drilled {
    ($by:path) => {
        $by!(fn rows() -> u32 { 6 });
        fn drills() -> u32 { 2 }
    };
}

macro_rules! bedded {
    ($by:path) => {
        $by!(fn thinned(&self) -> u32 { 9 });
        fn pricked(&self) -> u32 { 1 }
    };
}

mod plot {
    drilled!(sown);

    pub fn seeded() -> u32 {
        rows() * drills()
    }
}

struct Frame;

impl Frame {
    bedded!(sown);
}

trait Nursery {
    bedded!(sown);
}

struct Cloche;

impl Nursery for Cloche {}

// path: and it calls the macro where a statement begins, whatever comes
// after the call: the end of the block, a method, an operator. One of the
// library's macros is called by such a path as well
macro_rules! potted {
    ($by:path, $bulbs:expr) => {{
        let trays = { $by!($bulbs) };
        let label = { $by!($bulbs).to_string() };
        let spare = { $by![$bulbs] + 1 };
        let heavy = { $by!($bulbs) as u64 * 1_000_000_000_000 };
        let even = { $by!($bulbs) == 6 };
        let late = if $bulbs > 20 { $by!($bulbs) } else { 0 };
        (trays, label, spare, heavy, even, late)
    }};
}

macro_rules! pegged {
    ($say:path, $write:path, $bed:expr) => {{
        $say!("bed {}", $bed);
        let tag = { $write!("{}-{}", $bed, $bed * 2) };
        let width = { $write!("{:>4}", $bed).len() };
        (tag, width)
    }};
}

// (a statement that a macro matches may begin with such a call, too)
macro_rules! held {
    ($whole:stmt) => {{
        let kept = { $whole };
        kept
    }};
}

macro_rules! sieved {
    ($say:path, $by:path, $loam:expr) => {
        in_turn!($say!("sieved {}", $loam); let fine = held!($by!($loam) + 1); fine * 2)
    };
}

// a long row of parts that may each be left out: every one of them is
// tried at the first token, and that is no endless matching
macro_rules! rotation {
    ($(peas $p:literal)? $(beans $b:literal)? $(leeks $l:literal)? $(kale $k:literal)?
     $(chard $c:literal)? $(beet $t:literal)? $(swede $s:literal)? $(carrot $r:literal)?
     $(onion $o:literal)? $(garlic $g:literal)? $(marrow $m:literal)? $(squash $q:literal)?
     $(radish $d:literal)? $(turnip $u:literal)? $(celery $y:literal)? $(fennel $f:literal)?
     $(endive $e:literal)? $(salsify $z:literal)? ; $fallow:literal) => {
        0 $(+ $p)? $(+ $b)? $(+ $l)? $(+ $k)? $(+ $c)? $(+ $t)? $(+ $s)? $(+ $r)? $(+ $o)?
          $(+ $g)? $(+ $m)? $(+ $q)? $(+ $d)? $(+ $u)? $(+ $y)? $(+ $f)? $(+ $e)? $(+ $z)?
          + $fallow
    };
}

fn main() {
    let mut dug = 0;
    println!("{:?} {}", both_ends!({ dug += 5; dug }), dug);

    println!("{} {}", halved!(6 + 4), halved!(if dug > 5 { 30 } else { 2 }));

    println!("{} {} {}", onions(), leeks(), PATHS);
    println!("{} / {} / {:?}", turned(Soil::Clay), turned(Soil::Loam), Soil::Loam);

    println!("{}", longer_row("runner beans", "peas"));

    println!(
        "{} {} {} {} {}",
        tagged!("kale"),
        tagged!(12),
        tagged!(-2.5),
        tagged!('k'),
        tagged!(true)
    );
    println!("{} {}", below_zero!(-3), below_zero!(4));

    let seed = Seed { name: String::from("chard"), days: 60 };
    println!("{:?} {} {}", seed, seed == seed.clone(), Stake { height: 1.8 }.height);

    for count in [0, 2, 5, 40] {
        print!(
            "{} ",
            sort_of!(count, 0 => "none", 1 | 2 => "a few", 3..=9 => "some", _ => "plenty")
        );
    }
    println!();
    println!(
        "{} {} {}",
        one_of_two!(Some(3), Some(3) | None),
        one_of_two!(Some(4), Some(3) | None),
        one_of_two!('q', 'a'..='f' | 'x'..='z')
    );

    println!(
        "{} {} {}",
        through!(tools::longest, 3, 9),
        through!(u32::pow, 2, 5),
        through!(shown, "twine")
    );
    println!("{:?} {:?}", fresh!(tools::Trug), fresh!(String));

    println!("{}", in_turn!(let rows = 4; let each = rows * 3; rows + each));

    println!(
        "{} {} {}",
        how_many!(),
        how_many!(a b c),
        how_many!(sow (in March) [under glass] { and wait } ; done)
    );
    println!("[{}]", said_again!(sow (broad, thin) => rows[2] ; 'a' "b" 3.5));

    let mut row = empty_row!(&str);
    row.push("sorrel");
    println!("{:?} {:?}", row, empty_row!((u8, Vec<char>)));
    println!("{} {}", room_for!(u16), room_for!([i64; 3]));

    let shed = Shed { spades: 2, forks: 1, twine: String::from("jute") };
    println!("{:?} {:?} {} {}", shed, Lean {}, shed.forks, shed.twine);

    let mut canes = 4;
    staked!(, canes += 2;);
    staked!(, 7);
    staked!(, fn tied() -> u32 { 3 });
    staked!(pub(crate), fn netted() -> u32 { 5 });
    staked!(, sown!(let twigs = canes * 2;););
    staked!(, if canes > 5 { canes += 10 });
    println!("{} {} {} {}", canes, tied(), netted(), twigs);

    println!("{:?} {:?}", potted!(halved, 12), potted!(halved, 30));
    println!("{:?}", pegged!(println, format, 7));
    println!("{}", sieved!(println, halved, 16));

    // (`macro_rules` is a name like any other, with no word after it)
    let mut macro_rules = canes;
    macro_rules -= twigs;
    println!("{}", macro_rules);

    println!(
        "{} {} {}",
        plot::seeded(),
        Frame.thinned() + Frame.pricked(),
        Cloche.thinned() - Cloche.pricked()
    );
    println!(
        "{} {} {}",
        rotation!(; 1),
        rotation!(salsify 40 ; 2),
        rotation!(peas 1 kale 2 celery 4 salsify 8 ; 16)
    );
}
