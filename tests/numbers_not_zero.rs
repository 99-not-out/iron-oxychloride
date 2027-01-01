// The numbers that are not 0: how one is made, what it has of the number that
// it is, and what the library's traits do with it.

use std::collections::{BTreeSet, HashMap};
use std::fmt::{Debug, Display};
use std::num::{NonZero, NonZeroI128, NonZeroI32, NonZeroI8, NonZeroU16, NonZeroU32, NonZeroU64};
use std::num::{NonZeroU8, NonZeroUsize};

// An identity that is never 0, as an index into a table has it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Berth(NonZeroU32);

impl Berth {
    const FIRST: Berth = Berth(NonZeroU32::MIN);

    fn at(index: usize) -> Option<Berth> {
        let number = u32::try_from(index).ok()?.checked_add(1)?;
        NonZeroU32::new(number).map(Berth)
    }

    fn index(self) -> usize {
        self.0.get() as usize - 1
    }

    fn next(self) -> Option<Berth> {
        self.0.checked_add(1).map(Berth)
    }
}

fn shown(all: &[&dyn Display]) -> String {
    all.iter()
        .map(|one| one.to_string())
        .collect::<Vec<_>>()
        .join(" ")
}

fn twice<T: Copy + Debug + Into<u32>>(number: T) -> u32 {
    let plain: u32 = number.into();
    plain * 2
}

fn share(crates: u32, holds: NonZeroU32) -> (u32, u32) {
    (crates / holds, crates % holds)
}

fn main() {
    println!("{:?} {:?}", NonZeroU8::new(0), NonZeroU8::new(200));
    println!("{:?} {:?}", NonZero::new(-7i64), NonZero::<u16>::new(9));
    println!("{} {}", NonZeroI8::MIN, NonZeroI8::MAX);
    println!(
        "{} {} {}",
        NonZeroU16::MIN,
        NonZeroI128::MAX,
        NonZeroUsize::BITS
    );
    println!("{}", unsafe { NonZeroU64::new_unchecked(1 << 40) });

    let berths: Vec<Berth> = (0..4).filter_map(Berth::at).collect();
    println!("{:?} {}", berths[2], berths[2].index());
    println!(
        "{} {:?}",
        Berth::FIRST == berths[0],
        Berth(NonZeroU32::MAX).next()
    );
    println!("{:?}", berths.iter().max());
    println!(
        "{:?} {:?}",
        Berth::at(usize::MAX),
        Berth::at(7).and_then(Berth::next)
    );

    let six = NonZeroU32::new(6).unwrap();
    let mut depths: HashMap<NonZeroU32, &str> = HashMap::new();
    depths.insert(six, "six");
    depths.insert(NonZeroU32::MIN, "one");
    println!("{:?} {:?}", depths.get(&six), depths.get(&NonZeroU32::MAX));
    let sorted: BTreeSet<NonZeroI8> = [5, -3, 1].into_iter().flat_map(NonZeroI8::new).collect();
    println!("{sorted:?}");
    println!("{} {:?}", six > NonZeroU32::MIN, six.cmp(&NonZeroU32::MAX));

    println!("[{six:>4}] [{six:04}] [{six:<3?}] {six:+} {six:#x} {six:b} {six:o}");
    println!("{}", shown(&[&six, &NonZeroI8::MIN, &7]));

    println!(
        "{:?} {:?}",
        six.checked_add(4),
        NonZeroU32::MAX.checked_add(1)
    );
    println!(
        "{:?} {:?}",
        six.checked_mul(six),
        NonZeroU32::MAX.checked_mul(six)
    );
    println!(
        "{} {}",
        six.saturating_add(4),
        NonZeroU32::MAX.saturating_mul(six)
    );
    println!("{:?} {}", six.checked_pow(3), six.saturating_pow(90));
    println!(
        "{} {} {}",
        six.leading_zeros(),
        six.trailing_zeros(),
        six.count_ones()
    );
    println!("{} {} {}", six.is_power_of_two(), six.ilog2(), six.ilog10());
    println!("{:?}", six.checked_next_power_of_two());

    let low = NonZeroI32::new(-12).unwrap();
    println!("{} {} {}", low.abs(), low.unsigned_abs(), -low);
    println!("{} {}", low.is_negative(), low.is_positive());
    println!(
        "{:?} {:?}",
        NonZeroI8::MIN.checked_abs(),
        NonZeroI8::MIN.checked_neg()
    );
    println!("{}", NonZeroI8::MIN.wrapping_abs());

    println!("{:?}", share(20, six));
    println!("{} {}", six | NonZeroU32::MIN, six | 16);
    let mut flags = NonZeroU8::MIN;
    flags |= 4;
    println!("{flags}");

    println!("{} {}", u32::from(six), twice(six));
    println!("{} {}", NonZeroU64::from(six), twice(4u8));
    println!(
        "{:?} {:?}",
        NonZeroU8::try_from(3),
        NonZeroU8::try_from(0u8).map_err(|e| e.to_string())
    );
    println!(
        "{:?}",
        NonZeroU8::try_from(NonZeroU32::new(300).unwrap()).is_err()
    );
    println!(
        "{:?} {:?}",
        "41".parse::<NonZeroU8>(),
        "0".parse::<NonZeroU8>()
    );
    println!("{:?}", "-4".parse::<NonZeroI8>());
    for text in ["0", "256", "", "x"] {
        println!("{}", text.parse::<NonZeroU8>().unwrap_err());
    }

    let mut kept = [six; 2];
    kept[1] = NonZeroU32::MIN;
    let lent = &mut kept[0];
    *lent = NonZeroU32::new(8).unwrap();
    println!("{kept:?} {six}");
    println!(
        "{} {}",
        size_of::<NonZeroU16>(),
        size_of::<Option<NonZeroU16>>()
    );
    match NonZeroUsize::new(3) {
        Some(n) if n.get() > 2 => println!("more than two: {n}"),
        other => println!("{other:?}"),
    }
}
