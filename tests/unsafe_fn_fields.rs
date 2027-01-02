// A pointer to an `unsafe fn` is copied as one to any other function is: a
// table of them is read through a `&`.
#[derive(Clone, Copy)]
struct Table {
    name: &'static str,
    twice: unsafe fn(u32) -> u32,
    shown: fn(u32) -> String,
}

unsafe fn doubled(n: u32) -> u32 {
    n * 2
}

unsafe fn squared(n: u32) -> u32 {
    n * n
}

fn plain(n: u32) -> String {
    format!("<{n}>")
}

static TABLES: [Table; 2] = [
    Table {
        name: "doubled",
        twice: doubled,
        shown: plain,
    },
    Table {
        name: "squared",
        twice: squared,
        shown: plain,
    },
];

fn run(table: &Table, n: u32) -> String {
    let twice = table.twice;
    let shown = table.shown;
    // SAFETY: neither asks anything of its caller
    unsafe {
        format!(
            "{} {} {}",
            table.name,
            shown(twice(n)),
            (table.shown)((table.twice)(n + 1))
        )
    }
}

fn same(a: &Table, b: &Table) -> bool {
    a.twice as *const () == b.twice as *const ()
}

fn main() {
    for table in &TABLES {
        println!("{}", run(table, 5));
    }
    let copied = TABLES[1];
    println!(
        "{} {}",
        same(&copied, &TABLES[1]),
        same(&TABLES[0], &copied)
    );
    let of_each: Vec<unsafe fn(u32) -> u32> = TABLES.iter().map(|t| t.twice).collect();
    let first = of_each[0];
    println!("{}", unsafe { first(4) + of_each[0](1) + of_each[1](3) });
}
