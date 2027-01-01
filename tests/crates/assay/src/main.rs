use acid::{printed, Listed, Printed};

mod derived {
    use super::*;

    /// It's a "ship".
    #[derive(Listed, Clone)]
    // (a comment that is not there)
    #[acid(hull = "oak", mast::tall)]
    /** and
    a block */
    #[cfg_attr(all(), acid(one), acid(two = 2))]
    #[cfg(all())]
    #[derive(PartialEq)]
    #[allow(dead_code)]
    pub struct Ship<'a, T: Copy + 'a>
    where
        T: Sized,
    {
        #[cfg(any())]
        /// gone, and this as well
        gone: Vec<(u8, Missing)>,
        /// There to stay.
        #[cfg_attr(any(), acid(never))]
        r#type: &'a [T; 3],
        #[cfg(all())]
        #[acid]
        pub(crate) b: Vec<Vec<u8>>, // a note
        c: fn(u8) -> i32,
    }
}

mod printed_ones {
    use super::*;

    #[derive(Printed)]
    #[allow(dead_code)]
    #[repr(u8)]
    pub enum Hold {
        Fore = 3 + 4,
        #[cfg(all())]
        Aft,
    }
}

mod printed_more {
    use super::*;

    #[derive(Printed)]
    #[allow(dead_code)]
    pub enum Cargo {
        #[cfg(any())]
        Gone(u8),
        Box {
            #[cfg(any())]
            no: u8,
        },
        Crate(#[cfg(any())] u8, i8),
        Sack,
    }

    #[printed(x + 1, "k")]
    #[allow(dead_code)]
    #[cfg_attr(all(), acid::same_item)]
    pub(super) fn sail(#[allow(unused)] to: &str) -> u8 {
        let _ = to; 7
    }
}

macro_rules! handed {
    ($i:ident $t:tt $e:expr, $ty:ty, $p:path, $b:block, $($rest:tt)*) => {
        acid::list!($i $t $e, $ty, $p, $b $($rest)*)
    };
}

macro_rules! own {
    () => {
        acid::print!($crate::x)
    };
}

macro_rules! twice_of {
    ($e:expr) => {
        [acid::twice!(bare $e), acid::twice!(grouped $e), acid::twice!(placed $e)]
    };
}

fn main() {
    println!("{:?} {:?}", twice_of!(1 + 2), twice_of!(3));
    println!("{} {}", acid::twice!(bare 1 + 2), acid::twice!(grouped 1 + 2));
    println!("{}", derived::LISTED);
    println!("{}", printed_ones::PRINTED);
    println!("{}", printed_more::PRINTED);
    println!("{} {}", printed_more::GIVEN, printed_more::sail("x"));
    println!("{}", acid::list!(a->b, -1.5e3f32 "x\n" 'c' b"z" a..=b && c, 'life &&x x>>=1
        [1,2] {a;} $y r#fn
        é(λ)+ x));
    let documented = acid::list!(a /// what "it" is
        //! and isn't
        b);
    println!("{documented}");
    println!("{}", acid::print!(a->b {c}{ d } f(x , y) :: <T> /* no */ ; 'a : x.y . z));
    println!("{}", handed!(name (tree) 1 + 2, Vec<u8>, a::b, { 1 }, x y));
    println!("{}", own!());
    println!("{}", acid::all_that_is_made!());
}
