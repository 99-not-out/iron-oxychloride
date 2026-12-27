// What a block declares is the block's own: two functions can each have a constant, a function
// or a struct of the same name, and one of them can hide something of the module's.

const LIMIT: usize = 10;

fn helper() -> &'static str {
    "the module's"
}

#[derive(Debug)]
struct Tile(u8);

fn small() -> usize {
    const LIMIT: usize = 3; // hides the module's
    const STEP: usize = 1;
    fn helper() -> &'static str {
        "small's"
    }
    #[derive(Debug)]
    struct Tile {
        side: u8,
    }
    println!("{} {:?}", helper(), Tile { side: 2 });
    LIMIT + STEP
}

fn large() -> usize {
    const STEP: usize = 100; // another function's STEP is another constant
    static NAME: &str = "large";
    fn helper() -> String {
        format!("{}'s", NAME)
    }
    #[derive(Debug, Clone, PartialEq)]
    enum Tile {
        Blank,
        Marked(u8),
    }
    impl Tile {
        fn mark(&self) -> u8 {
            match self {
                Tile::Blank => 0,
                Tile::Marked(n) => *n,
            }
        }
    }
    let tile = Tile::Marked(7);
    println!("{} {:?} {} {:?}", helper(), tile, tile.mark() + Tile::Blank.mark(), tile.clone() == Tile::Blank);
    LIMIT + STEP // the module's LIMIT
}

fn nested() -> usize {
    const STEP: usize = 5;
    let inner = {
        const STEP: usize = 7; // a block inside hides what is outside it
        STEP * 2
    };
    let closure = || {
        const STEP: usize = 9;
        STEP
    };
    inner + STEP + closure()
}

trait Shape {
    fn sides(&self) -> u32;
}

fn shapes() -> u32 {
    struct Local;
    impl Shape for Local {
        fn sides(&self) -> u32 {
            3
        }
    }
    fn count(shape: &dyn Shape) -> u32 {
        shape.sides()
    }
    count(&Local)
}

fn more_shapes() -> u32 {
    struct Local(u32);
    impl Shape for Local {
        fn sides(&self) -> u32 {
            self.0
        }
    }
    fn count(shape: &dyn Shape) -> u32 {
        shape.sides() * 2
    }
    type Pair = (Local, Local);
    let pair: Pair = (Local(4), Local(5));
    count(&pair.0) + count(&pair.1)
}

mod depot {
    pub fn stock() -> u32 {
        const STEP: u32 = 2; // a module's functions are no different
        fn helper() -> u32 {
            STEP * 20
        }
        helper() + super::LIMIT as u32
    }

    pub fn spare() -> u32 {
        const STEP: u32 = 3;
        fn helper() -> u32 {
            STEP * 30
        }
        helper()
    }
}

// A length of an array can name a constant of the block, and so can another constant there.
fn rows() -> usize {
    const WIDTH: usize = 3;
    const AREA: usize = WIDTH * 2;
    struct Sheet {
        cells: [u8; AREA],
    }
    let sheet = Sheet { cells: [1; AREA] };
    let row = [0u8; WIDTH];
    sheet.cells.len() * 10 + row.len()
}

fn columns() -> usize {
    const WIDTH: usize = 5;
    let column: [u8; WIDTH] = [2; WIDTH];
    fn total(cells: [u8; WIDTH]) -> usize {
        cells.iter().map(|c| *c as usize).sum()
    }
    total(column) + [0u8; LIMIT].len() // the module's LIMIT
}

// The methods of two types can each declare something of the same name, and so can the
// methods of two impls of one type.
struct Kettle;
struct Pan;

impl Kettle {
    fn boil(&self) -> u32 {
        const HEAT: u32 = 100;
        fn steam() -> u32 {
            HEAT / 4
        }
        HEAT + steam()
    }
}

impl Pan {
    fn boil(&self) -> u32 {
        const HEAT: u32 = 180;
        fn steam() -> u32 {
            HEAT / 9
        }
        HEAT + steam()
    }
}

impl Shape for Kettle {
    fn sides(&self) -> u32 {
        const HEAT: u32 = 1;
        HEAT
    }
}

impl Shape for Pan {
    fn sides(&self) -> u32 {
        const HEAT: u32 = 2;
        HEAT
    }
}

// Each thread has its own of what a function keeps for itself, and each function its own.
fn ticked() -> u32 {
    use std::cell::Cell;
    thread_local! {
        static SEEN: Cell<u32> = Cell::new(0);
    }
    SEEN.with(|seen| {
        seen.set(seen.get() + 1);
        seen.get()
    })
}

fn tocked() -> u32 {
    use std::cell::Cell;
    thread_local! {
        static SEEN: Cell<u32> = Cell::new(40);
    }
    SEEN.with(|seen| {
        seen.set(seen.get() + 2);
        seen.get()
    })
}

fn main() {
    println!("{} {}", rows(), columns());
    println!("{} {} {} {}", Kettle.boil(), Pan.boil(), Kettle.sides(), Pan.sides());
    println!("{} {} {} {}", ticked(), tocked(), ticked(), tocked());
    println!("{} {}", small(), large());
    println!("{}", nested());
    println!("{} {}", shapes(), more_shapes());
    println!("{} {}", depot::stock(), depot::spare());
    println!("{} {} {:?}", LIMIT, helper(), Tile(1));
}
