// Attributes in places that are neither an item nor a statement: on the
// elements of an array, the arguments of a call, a parameter, and the block
// that another block ends with.
#[derive(Debug)]
struct Lamp {
    lit: bool,
    #[allow(dead_code)]
    height: u32,
}

impl Lamp {
    fn raised(#[allow(unused_variables)] &self, #[cfg(any())] never: u8, by: u32) -> u32 {
        let Lamp {
            #[cfg(all())]
            height,
            #[cfg(any())]
            weight,
            ..
        } = self;
        height + by
    }
}

fn beam(#[allow(unused_variables)] tower: &str, #[cfg(any())] never: u8, range: u32) -> u32 {
    range * 2
}

fn side() -> &'static str {
    #[cfg(all())]
    {
        "port"
    }
    #[cfg(any())]
    {
        "starboard"
    }
}

fn other_side() -> u8 {
    #[cfg(any())]
    {
        1
    }
    #[cfg(all())]
    {
        2
    }
}

fn by_kind(n: u32) -> u32 {
    #[cfg(any())]
    if n > 1 {
        return 100;
    }
    #[cfg(all())]
    if n > 1 {
        return 200;
    }
    n
}

fn total(ns: &[u32]) -> u32 {
    ns.iter().sum()
}

fn main() {
    let shown = [
        1,
        #[cfg(any())]
        2,
        #[cfg(all())]
        3,
        #[cfg(any())]
        4,
    ];
    println!("{shown:?}");
    let first = [
        #[cfg(any())]
        "left out",
        "kept",
    ];
    println!("{first:?} {}", first.len());
    println!("{}", beam("Skerry", 7));
    println!(
        "{}",
        u32::pow(
            #[cfg(any())]
            9,
            2,
            #[cfg(all())]
            5,
        )
    );
    println!("{} {} {} {}", side(), other_side(), by_kind(1), by_kind(2));
    let inner = {
        #[cfg(any())]
        {
            3
        }
        #[cfg(not(any()))]
        {
            4
        }
    };
    println!("{}", inner + 1);
    println!(
        "{}",
        total(&[
            #[cfg(all())]
            1,
            #[cfg(any())]
            2,
            4
        ])
    );
    println!(
        "{:?}",
        Lamp {
            #[cfg(any())]
            lit: false,
            #[cfg(all())]
            lit: true,
            height: 30,
        }
    );
    println!(
        "{}",
        Lamp {
            lit: false,
            height: 3
        }
        .raised(4)
    );
    println!(
        "{:?}",
        vec![
            #[cfg(any())]
            1,
            2,
            #[cfg(any())]
            no_such_macro!(3).x::<u8, 4>()
        ]
    );
    println!(
        "{:?}",
        (
            #[cfg(all())]
            1,
            #[cfg(any())]
            2,
            "three"
        )
    );
    println!(
        "{:?}",
        [1, 2]
            .iter()
            .map(
                #[inline(always)]
                |n| n * 2
            )
            .collect::<Vec<_>>()
    );
    let halves = |#[allow(unused_variables)] spare: u8, n: u32| n / 2;
    println!("{}", halves(0, 9));
}
