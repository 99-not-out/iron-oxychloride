// A cast in what a macro is given: the type that `as` is to ends where an
// operator begins, as it does anywhere else. Only where a macro asks for a
// type does a `+` go on with it.

trait Hail {
    fn hail(&self) -> String;
}

struct Horn(u8);

impl Hail for Horn {
    fn hail(&self) -> String {
        format!("horn {}", self.0)
    }
}

macro_rules! same {
    ($value:expr) => {
        $value
    };
}

macro_rules! twice {
    ($value:expr) => {
        $value + $value
    };
}

macro_rules! all {
    ($($value:expr),* $(,)?) => {
        vec![$($value),*]
    };
}

macro_rules! then {
    ($first:stmt; $last:expr) => {{
        $first;
        $last
    }};
}

macro_rules! boxed {
    ($made:expr => $kind:ty) => {{
        let held: Box<$kind> = Box::new($made);
        held
    }};
}

macro_rules! width {
    ($kind:ty) => {
        std::mem::size_of::<$kind>()
    };
}

#[allow(redundant_semicolons)]
fn main() {
    let fathoms = 300u16;
    let low = -3i32;

    // each operator that can follow the type
    println!(
        "{} {} {} {} {}",
        same!(fathoms as u8 + 1),
        same!(fathoms as u8 - 1),
        same!(fathoms as u8 * 2),
        same!(fathoms as u8 / 2),
        same!(fathoms as u8 % 7)
    );
    println!(
        "{} {} {} {}",
        same!(fathoms as u32 + fathoms as u32),
        same!(1 + fathoms as u8 + 1),
        same!(low as i64 + low as i64 * 2),
        same!(low as u8 as u32 + 1)
    );
    println!(
        "{} {} {} {}",
        same!(fathoms as u8 == 44),
        same!(fathoms as u8 != 44 || low as u8 > 9),
        same!(fathoms as u32 >= 300 && low as i8 <= -3),
        same!(fathoms as u8 & 0x0f | 0x40 ^ 1)
    );
    println!("{} {}", twice!(fathoms as u8 + 1), twice!(fathoms as f64 + 0.25));

    // with spaces left out, and in a row of them
    println!("{:?}", all![fathoms as u8+1, low as u8-1, fathoms as u8+fathoms as u8,]);

    // in a statement that a macro takes, and in a macro given to another
    let sum = then!(let reach = fathoms as i64 + 12; reach + low as i64 + 4);
    println!("{} {}", sum, same!(twice!(fathoms as u8 + 1) + 1));

    // a path with types of its own, a reference and a pointer-sized number
    let depths = [4u8, 5, 6];
    println!(
        "{} {} {}",
        same!(depths.len() as u64 + 1),
        same!(depths[0] as usize + depths.iter().map(|d| *d as usize + 1).sum::<usize>()),
        same!(u8::MAX as u16 + 1)
    );

    // where a macro asks for a type, a `+` goes on with it
    let horn = boxed!(Horn(3) => dyn Hail + Send);
    println!("{} {}", horn.hail(), width!(u16) + width!(u8));
    let loud: Box<dyn Hail> = boxed!(Horn(4) => dyn Hail + 'static);
    println!("{}", loud.hail());
}
