// What one macro matched it may hand to another, and there it is no longer
// the tokens it was written with: an expression is one whole expression, a
// type one whole type. So the second macro can match it again as some kinds
// and not as others. Each `as_...!` here says whether it was handed one thing
// of its kind; each `hand_on_...!` matches one thing and shows it to those.

macro_rules! as_expr {
    ($x:expr) => { print!(" expr") };
    ($($rest:tt)*) => { print!(" .   ") };
}

macro_rules! as_type {
    ($x:ty) => { print!(" ty") };
    ($($rest:tt)*) => { print!(" . ") };
}

macro_rules! as_name {
    ($x:ident) => { print!(" ident") };
    ($($rest:tt)*) => { print!(" .    ") };
}

macro_rules! as_tree {
    ($x:tt) => { print!(" tt") };
    ($($rest:tt)*) => { print!(" . ") };
}

macro_rules! as_literal {
    ($x:literal) => { print!(" literal") };
    ($($rest:tt)*) => { print!(" .      ") };
}

macro_rules! as_lifetime {
    ($x:lifetime) => { print!(" lifetime") };
    ($($rest:tt)*) => { print!(" .       ") };
}

macro_rules! as_pattern {
    ($x:pat) => { print!(" pat") };
    ($($rest:tt)*) => { print!(" .  ") };
}

macro_rules! as_plain_pattern {
    ($x:pat_param) => { print!(" param") };
    ($($rest:tt)*) => { print!(" .    ") };
}

macro_rules! as_path {
    ($x:path) => { print!(" path") };
    ($($rest:tt)*) => { print!(" .   ") };
}

macro_rules! as_block {
    ($x:block) => { print!(" block") };
    ($($rest:tt)*) => { print!(" .    ") };
}

macro_rules! as_visibility {
    ($x:vis) => { print!(" vis") };
    ($($rest:tt)*) => { print!(" .  ") };
}

macro_rules! as_statement {
    ($x:stmt) => { print!(" stmt") };
    ($($rest:tt)*) => { print!(" .   ") };
}

macro_rules! as_item {
    ($x:item) => { print!(" item") };
    ($($rest:tt)*) => { print!(" .   ") };
}

macro_rules! as_meta {
    ($x:meta) => { print!(" meta") };
    ($($rest:tt)*) => { print!(" .   ") };
}

// The kinds that are left out of a list below are those that rustc will not
// so much as try: handed an expression, say, where a path may be, it stops.

macro_rules! hand_on_expr {
    ($x:expr) => {
        print!("{:9}{:22}", "expr", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_visibility!($x);
        as_statement!($x);
        println!();
    };
}

macro_rules! hand_on_type {
    ($x:ty) => {
        print!("{:9}{:22}", "ty", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_block!($x); as_visibility!($x);
        println!();
    };
}

// A type that is a path, and no more, can be read as one again.
macro_rules! hand_on_named_type {
    ($x:ty) => {
        print!("{:9}{:22}", "ty", stringify!($x));
        as_type!($x); as_path!($x);
        println!();
    };
}

macro_rules! hand_on_literal {
    ($x:literal) => {
        print!("{:9}{:22}", "literal", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_visibility!($x);
        as_statement!($x);
        println!();
    };
}

macro_rules! hand_on_lifetime {
    ($x:lifetime) => {
        print!("{:9}{:22}", "lifetime", stringify!($x));
        as_name!($x); as_tree!($x); as_literal!($x); as_lifetime!($x); as_pattern!($x);
        as_plain_pattern!($x); as_path!($x); as_visibility!($x); as_meta!($x);
        println!();
    };
}

macro_rules! hand_on_pattern {
    ($x:pat) => {
        print!("{:9}{:22}", "pat", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_block!($x);
        as_visibility!($x);
        println!();
    };
}

macro_rules! hand_on_path {
    ($x:path) => {
        print!("{:9}{:22}", "path", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_path!($x);
        as_block!($x); as_visibility!($x); as_statement!($x);
        println!();
    };
}

macro_rules! hand_on_block {
    ($x:block) => {
        print!("{:9}{:22}", "block", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_path!($x);
        as_block!($x); as_visibility!($x); as_statement!($x); as_meta!($x);
        println!();
    };
}

macro_rules! hand_on_visibility {
    ($x:vis lamp) => {
        print!("{:9}{:22}", "vis", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_path!($x);
        as_block!($x); as_visibility!($x); as_meta!($x);
        println!();
    };
}

macro_rules! hand_on_statement {
    ($x:stmt) => {
        print!("{:9}{:22}", "stmt", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_visibility!($x);
        as_statement!($x);
        println!();
    };
}

macro_rules! hand_on_item {
    ($x:item) => {
        print!("{:9}{:22}", "item", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_path!($x);
        as_block!($x); as_visibility!($x); as_statement!($x); as_item!($x); as_meta!($x);
        println!();
    };
}

macro_rules! hand_on_meta {
    ($x:meta) => {
        print!("{:9}{:22}", "meta", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_block!($x); as_visibility!($x); as_meta!($x);
        println!();
    };
}

// A name, a lifetime and a token tree are handed on as they were written:
// they are still the tokens that they were.
macro_rules! hand_on_name {
    ($x:ident) => {
        print!("{:9}{:22}", "ident", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_path!($x);
        as_block!($x); as_visibility!($x); as_statement!($x); as_meta!($x);
        println!();
    };
}

macro_rules! hand_on_tree {
    ($x:tt) => {
        print!("{:9}{:22}", "tt", stringify!($x));
        as_expr!($x); as_type!($x); as_name!($x); as_tree!($x); as_literal!($x);
        as_lifetime!($x); as_pattern!($x); as_plain_pattern!($x); as_path!($x);
        as_block!($x); as_visibility!($x); as_statement!($x); as_meta!($x);
        println!();
    };
}

// So a rule that is written with tokens of its own finds them in a name or a
// token tree that was handed on, and never in an expression or a literal.
macro_rules! which_lamp {
    (4) => { "the number four" };
    (fog) => { "the fog lamp" };
    ('dusk) => { "the dusk light" };
    ($($other:tt)*) => { "none that is known" };
}

macro_rules! lamp_by_expr { ($x:expr) => { which_lamp!($x) }; }
macro_rules! lamp_by_literal { ($x:literal) => { which_lamp!($x) }; }
macro_rules! lamp_by_name { ($x:ident) => { which_lamp!($x) }; }
macro_rules! lamp_by_tree { ($x:tt) => { which_lamp!($x) }; }
macro_rules! lamp_by_lifetime { ($x:lifetime) => { which_lamp!($x) }; }

// An expression that was handed on is still one expression where it is used.
macro_rules! twice { ($x:expr) => { $x * 2 }; }
macro_rules! twice_over { ($x:expr) => { twice!($x) + twice!($x) }; }

// What was matched as a statement or an item, and handed on, is run or
// declared where the second macro writes it.
macro_rules! run { ($s:stmt) => { $s; }; }
macro_rules! declare { ($i:item) => { $i }; }
macro_rules! run_through { ($s:stmt) => { run!($s) }; }
macro_rules! declare_through { ($i:item) => { declare!($i); }; }

// A macro can be named by a name that was matched: and by a path that was,
// where a statement or an item begins, though nowhere else.
macro_rules! ask { ($which:ident, $x:tt) => { $which!($x) }; }
macro_rules! run_by { ($which:path, $s:stmt) => { $which!($s); }; }
macro_rules! declare_by { ($which:path, $i:item) => { $which! { $i } }; }

fn main() {
    hand_on_expr!(7);
    hand_on_expr!(-7);
    hand_on_expr!("lit");
    hand_on_expr!(false);
    hand_on_expr!(keeper);
    hand_on_expr!(tower::keeper);
    hand_on_expr!(beam + 2);
    hand_on_expr!({ beam });
    hand_on_expr!((beam));
    hand_on_expr!(trim(wick));
    hand_on_expr!([oil, wick]);
    hand_on_expr!(Lens { rings: 4 });
    hand_on_expr!(if dark { 1 } else { 0 });
    hand_on_expr!(|| lit);
    hand_on_expr!(sweep!());
    hand_on_type!(u16);
    hand_on_type!(tower::Lens);
    hand_on_type!(Vec<u16>);
    hand_on_type!(&str);
    hand_on_type!((u16, u16));
    hand_on_type!([u16; 4]);
    hand_on_type!(_);
    hand_on_type!(fn(u16) -> bool);
    hand_on_type!(dyn Shine);
    hand_on_named_type!(u16);
    hand_on_named_type!(Lens);
    hand_on_named_type!(tower::Lens);
    hand_on_named_type!(::tower::Lens);
    hand_on_named_type!(Vec<u16>);
    hand_on_named_type!(Self);
    hand_on_literal!(7);
    hand_on_literal!(-7);
    hand_on_literal!(2.5);
    hand_on_literal!("lit");
    hand_on_literal!('l');
    hand_on_literal!(b'l');
    hand_on_literal!(true);
    hand_on_lifetime!('dusk);
    hand_on_lifetime!('static);
    hand_on_lifetime!('_);
    hand_on_pattern!(Some(beam));
    hand_on_pattern!(_);
    hand_on_pattern!(1..=4);
    hand_on_pattern!(oil | wick);
    hand_on_pattern!((oil, _));
    hand_on_pattern!(beam);
    hand_on_pattern!(Lamp::Lit);
    hand_on_pattern!(-7);
    hand_on_pattern!(true);
    hand_on_pattern!(&beam);
    hand_on_pattern!(Lens { rings });
    hand_on_pattern!(ref mut beam);
    hand_on_pattern!(beam @ 1..=4);
    hand_on_pattern!([oil, wick]);
    hand_on_path!(beam);
    hand_on_path!(tower::beam);
    hand_on_path!(::tower::lamp::beam);
    hand_on_path!(Vec::<u16>);
    hand_on_path!(Vec<u16>);
    hand_on_path!(Self::Beam);
    hand_on_path!(crate::tower);
    hand_on_path!(self);
    hand_on_block!({});
    hand_on_block!({ beam });
    hand_on_block!({ let oil = 1; oil });
    hand_on_visibility!(pub lamp);
    hand_on_visibility!(pub(crate) lamp);
    hand_on_visibility!(pub(in crate::tower) lamp);
    hand_on_statement!(let oil = 1);
    hand_on_statement!(oil += 1);
    hand_on_statement!(trim());
    hand_on_statement!(beam);
    hand_on_statement!(7);
    hand_on_statement!({ beam });
    hand_on_statement!(struct Wick;);
    hand_on_statement!(fn trim() {});
    hand_on_statement!(;);
    hand_on_item!(fn trim() {});
    hand_on_item!(struct Wick;);
    hand_on_item!(pub struct Lens { rings: u16 });
    hand_on_item!(const OIL: u16 = 1;);
    hand_on_item!(mod tower {});
    hand_on_item!(use tower::Lens;);
    hand_on_meta!(inline);
    hand_on_meta!(derive(Debug));
    hand_on_meta!(doc = "the lamp room");
    hand_on_meta!(tower::lamp);
    hand_on_name!(beam);
    hand_on_name!(Lens);
    hand_on_name!(u16);
    hand_on_name!(self);
    hand_on_name!(Self);
    hand_on_name!(crate);
    hand_on_name!(r#loop);
    hand_on_tree!(beam);
    hand_on_tree!(7);
    hand_on_tree!(2.5);
    hand_on_tree!("lit");
    hand_on_tree!((oil));
    hand_on_tree!({ oil; wick });
    hand_on_tree!({});

    println!("{}", lamp_by_expr!(4));
    println!("{}", lamp_by_literal!(4));
    println!("{}", lamp_by_tree!(4));
    println!("{}", lamp_by_expr!(fog));
    println!("{}", lamp_by_name!(fog));
    println!("{}", lamp_by_tree!(fog));
    println!("{}", lamp_by_lifetime!('dusk));
    println!("{}", lamp_by_tree!('dusk));
    println!("{}", lamp_by_name!(oil));

    println!("{}", twice!(1 + 2));
    println!("{}", twice_over!(1 + 2));

    let mut oil = 3;
    run!(oil += 1);
    run_through!(oil *= 10);
    run_through!(let wick = oil + 2);
    println!("{} {}", oil, wick);

    declare!(fn trimmed() -> u16 { 12 });
    declare_through!(fn filled() -> u16 { 40 });
    declare_through!(
        struct Lens {
            rings: u16,
        }
    );
    let lens = Lens { rings: 4 };
    println!("{} {} {}", trimmed(), filled(), lens.rings);

    println!("{}", ask!(which_lamp, fog));
    println!("{}", ask!(which_lamp, 5));
    println!("{}", ask!(twice, 21));

    run_by!(run, oil += 2);
    declare_by!(declare, fn polished() -> u16 { 7 });
    declare_by!(declare, const BRASS: u16 = 8;);
    println!("{} {} {}", oil, polished(), BRASS);
}
