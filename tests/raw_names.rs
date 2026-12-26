// Words that Rust keeps for itself may still be names, written `r#word`.

#[derive(Debug)]
struct Parcel {
    r#type: &'static str,
    r#ref: u32,
}

impl Parcel {
    fn r#move(&self, r#as: u32) -> u32 {
        self.r#ref + r#as
    }
}

fn r#match(r#in: u32, r#where: u32) -> bool {
    r#in == r#where
}

macro_rules! labelled {
    ($name:ident) => {
        stringify!($name)
    };
}

macro_rules! weighed {
    ($name:ident = $grams:expr) => {
        let $name = $grams;
    };
}

// To a macro, a word of its rule is not the same word written `r#word`.
macro_rules! stamped {
    (r#express) => {
        "the raw word"
    };
    (express) => {
        "the bare word"
    };
}

fn main() {
    println!("{}, {}", stamped!(express), stamped!(r#express));

    let r#loop = 3;
    let r#fn = r#loop * 2;
    println!("{} {}", r#loop, r#fn);

    let sack = Parcel { r#type: "letter", r#ref: 41 };
    println!("{} {} {:?}", sack.r#type, sack.r#ref, sack);
    println!("{}", sack.r#move(9));

    println!("{} {}", r#match(4, 4), r#match(4, 5));

    // A name that needs no `r#` is the same name with it.
    let plain = 7;
    println!("{}", r#plain + 1);

    println!("{} {}", labelled!(r#type), labelled!(plain));
    weighed!(r#if = 250);
    println!("{}", r#if);
    println!("{}", stringify!(r#while r#plain plain));

    let r#let = [1, 2, 3];
    for r#for in r#let {
        print!("{} ", r#for);
    }
    println!();
}
