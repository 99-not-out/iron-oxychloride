// What a macro names is its own: a name that a macro writes and a name that
// its caller writes are two names, however alike they are spelled.

// The oven's `spare` is the macro's, and is not the baker's.
macro_rules! with_spare_tray {
    ($loaves:expr) => {{
        let spare = 1;
        $loaves * 2 + spare
    }};
}

// A name that is handed in is the caller's, and what is bound to it stays.
macro_rules! shelve {
    ($name:ident, $count:expr) => {
        let $name = $count;
    };
}

// `held` is the macro's own, so the caller may well have one too.
macro_rules! trade_places {
    ($left:ident, $right:ident) => {
        let held = $left;
        $left = $right;
        $right = held;
    };
}

// Each call has names of its own: this one calls itself, and every `batch`
// is another.
macro_rules! stack_trays {
    ($only:expr) => { $only };
    ($first:expr, $($rest:expr),+) => {{
        let batch = $first;
        batch + stack_trays!($($rest),+) * 10
    }};
}

// A label is a name too.
macro_rules! knead_until_done {
    ($work:block) => {
        'turn: loop {
            $work
            break 'turn;
        }
    };
}

// And so is what a format string names.
macro_rules! label_both {
    ($theirs:expr) => {{
        let crust = "the macro's crust";
        format!("{crust} / {}", $theirs)
    }};
}

// A macro may write a whole method, `self` and all.
macro_rules! weigher {
    ($method:ident, $field:ident) => {
        fn $method(&self) -> u32 {
            self.$field * self.count
        }
    };
}

struct Batch {
    count: u32,
    grams: u32,
    minutes: u32,
}

impl Batch {
    weigher!(total_grams, grams);
    weigher!(total_minutes, minutes);

    // A macro that is defined in a method knows the method's `self`.
    fn describe(&self) -> String {
        macro_rules! mine {
            ($field:ident) => {
                self.$field
            };
        }
        format!("{} loaves of {}g, {} minutes each", mine!(count), mine!(grams), mine!(minutes))
    }
}

fn main() {
    let spare = 20;
    println!("{}", with_spare_tray!(spare + 1));

    shelve!(rye, 12);
    shelve!(wheat, rye + 30);
    println!("{} {}", rye, wheat);

    let mut held = 3;
    let mut cooling = 9;
    trade_places!(held, cooling);
    println!("{} {}", held, cooling);

    let batch = 7;
    println!("{}", stack_trays!(batch, 2, 3));

    // A macro that is defined among a function's statements knows the names
    // that are there where it is defined, and goes on knowing them.
    let proving = 3;
    macro_rules! still_proving {
        () => {
            proving
        };
    }
    let proving = proving * 100;
    println!("{} {}", still_proving!(), proving);

    // It may change one of them.
    let mut baked = 0;
    macro_rules! bake {
        ($n:expr) => {
            baked += $n
        };
    }
    bake!(4);
    bake!(baked);
    println!("{}", baked);

    // The caller's `'turn` and the macro's are two loops.
    let mut folds = 0;
    let mut rounds = 0;
    'turn: loop {
        rounds += 1;
        knead_until_done!({
            folds += 1;
            if folds > 2 {
                break 'turn;
            }
        });
        if rounds > 50 {
            break;
        }
    }
    println!("{} {}", folds, rounds);

    let crust = "the baker's crust";
    println!("{}", label_both!(format!("{crust}")));
    println!("{}", label_both!(crust));

    let today = Batch { count: 6, grams: 450, minutes: 35 };
    println!("{} {}", today.total_grams(), today.total_minutes());
    println!("{}", today.describe());

    // What a macro matched and handed on to another is still the caller's.
    macro_rules! outer_tin {
        ($x:expr) => {{
            let tin = 100;
            inner_tin!($x) + tin
        }};
    }
    macro_rules! inner_tin {
        ($y:expr) => {{
            let tin = 1000;
            $y + tin
        }};
    }
    let tin = 5;
    println!("{}", outer_tin!(tin));

    // A closure's parameter that a macro names is the macro's.
    macro_rules! scaled {
        ($by:expr) => {
            |dough| dough * $by
        };
    }
    let dough = 3;
    let triple = scaled!(dough);
    println!("{}", triple(10));
}
