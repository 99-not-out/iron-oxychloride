// `<Type>::name` is `Type::name`: a function or a constant of the type's
// own, whether the type is the program's or the library's. It is what a
// macro writes of a type that it is given.

use std::collections::HashMap;

#[derive(Debug, PartialEq)]
struct Grid {
    width: u32,
}

impl Grid {
    const UNIT: u32 = 1;
    const CORNERS: [u8; 4] = [1, 2, 3, 4];

    fn new(width: u32) -> Grid {
        Grid { width }
    }

    fn square() -> Self {
        <Self>::new(2)
    }

    fn doubled(&self) -> Self {
        <Self>::new(self.width * <Self>::UNIT * 2)
    }

    fn width(&self) -> u32 {
        self.width
    }

    fn name() -> &'static str {
        "its own"
    }
}

struct Pair<T> {
    left: T,
    right: T,
}

impl<T: Copy> Pair<T> {
    fn both(item: T) -> Pair<T> {
        Pair { left: item, right: item }
    }

    fn of(left: T, right: T) -> Self {
        Pair { left, right }
    }

    fn swapped(&self) -> Pair<T> {
        <Pair<T>>::of(self.right, self.left)
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Lamp {
    Off,
    On(u8),
}

impl Lamp {
    const DIM: Lamp = Lamp::On(1);
}

mod yard {
    pub struct Gate {
        pub bars: u8,
    }

    impl Gate {
        pub const BARS: u8 = 5;

        pub fn new() -> Gate {
            Gate { bars: <Gate>::BARS }
        }
    }

    pub mod lane {
        pub fn gate() -> super::Gate {
            <super::Gate>::new()
        }
    }
}

type Fence = yard::Gate;

trait Named {
    const NAME: &'static str;
    const SIDES: (u8, u8);

    fn make() -> Self;

    fn name() -> &'static str;

    fn label() -> String {
        format!("{} of {}", <Self>::NAME, <Self>::name())
    }
}

impl Named for Grid {
    const NAME: &'static str = "grid";
    const SIDES: (u8, u8) = (4, 4);

    fn make() -> Self {
        <Grid>::new(9)
    }

    fn name() -> &'static str {
        "the trait's"
    }
}

impl Named for u8 {
    const NAME: &'static str = "byte";
    const SIDES: (u8, u8) = (0, 0);

    fn make() -> Self {
        <Self>::MAX
    }

    fn name() -> &'static str {
        "a number"
    }
}

fn made<T: Named>() -> (T, &'static str) {
    (<T>::make(), <T>::NAME)
}

macro_rules! fresh {
    ($kind:ty) => {
        <$kind>::new()
    };
    ($kind:ty, $($arg:expr),+) => {
        <$kind>::new($($arg),+)
    };
}

macro_rules! limit {
    ($kind:ty) => {
        <$kind>::MAX
    };
}

fn main() {
    // of a type of the program's
    let grid = <Grid>::new(3);
    println!("{:?} {} {}", grid, <Grid>::UNIT, <Grid>::width(&grid));
    println!("{:?} {:?}", <Grid>::square(), grid.doubled());
    let pair = <Pair<u8>>::both(4);
    let other = <Pair<char>>::of('a', 'b').swapped();
    println!("{} {} {} {}", pair.left, pair.right, other.left, other.right);
    println!("{:?} {:?} {:?}", <Lamp>::Off, <Lamp>::On(3), <Lamp>::DIM);
    println!("{}", <yard::Gate>::new().bars + <yard::Gate>::BARS);
    println!("{} {}", <crate::yard::Gate>::new().bars, yard::lane::gate().bars);
    println!("{} {}", <Fence>::new().bars, <Fence>::BARS);

    // what a trait gives the type is found the same way, after what the
    // type has of its own
    println!("{} {:?}", <Grid>::NAME, <Grid>::make());
    println!("{}, {}", <Grid>::name(), <Grid as Named>::name());
    println!("{}; {}", <Grid>::label(), <u8>::label());
    let (number, word): (u8, &str) = made();
    println!("{} {} {:?}", number, word, made::<Grid>());

    // of a type of the library's
    let mut row = <Vec<u8>>::new();
    row.push(7);
    let mut names = <HashMap<u8, String>>::new();
    names.insert(1, <String>::from("one"));
    let text = <String>::new();
    let spare = <Vec<u32>>::with_capacity(4);
    println!("{:?} {:?} {:?} {}", row, names, text, spare.len());
    println!("{:?} {:?}", <Option<u8>>::None, <Option<u8>>::Some(2));
    println!("{} {} {}", <u8>::MAX, <f64>::max(1.0, 2.5), <i32>::pow(2, 5));

    // written by a macro, of a type that it is given
    let made: Vec<i32> = fresh!(Vec<i32>);
    let built = fresh!(Grid, 6);
    let sorted = fresh!(std::collections::BTreeSet<u8>);
    println!("{:?} {:?} {:?} {} {}", made, built, sorted, limit!(u16), limit!(i8));

    // and as a value that is not called
    let grids: Vec<Grid> = [1, 2].iter().map(|&width| width).map(<Grid>::new).collect();
    println!("{:?}", grids);

    // a constant that is read so is a value of its own: what is done to it
    // is done to no other
    let mut corners = <Grid>::CORNERS;
    corners[0] = 9;
    let mut sides = <Grid as Named>::SIDES;
    sides.0 = 9;
    let mut rows = vec![<Grid>::CORNERS, <Grid>::CORNERS];
    rows[0][3] = 0;
    println!("{:?} {:?} {:?}", corners, sides, rows);
    println!("{:?} {:?}", <Grid>::CORNERS, <Grid as Named>::SIDES);
}
