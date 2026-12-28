// A number is made `from` another only where nothing can be lost on the way, on
// any machine: from a narrower type of its own kind, from a narrower unsigned
// type into a signed one, into a float from an integer that it has every value
// of, and from a bool. Whatever else is asked for is refused, with `into` as with
// `from`: it is `try_from` or `as` that says what becomes of what does not fit.

struct Sounding {
    fathoms: u64,
    casts: u16,
}

macro_rules! made {
    ($kind:ty, $number:expr) => {
        <$kind>::from($number)
    };
}

fn narrowed(count: u32) -> u8 {
    u8::from(count)
}

fn of_the_other_sign(count: u32) -> i32 {
    i32::from(count)
}

fn with_no_sign(depth: i8) -> u16 {
    u16::from(depth)
}

fn measured(length: i64) -> f64 {
    f64::from(length)
}

fn weighed(grains: i32) -> f32 {
    f32::from(grains)
}

fn halved(span: f64) -> f32 {
    f32::from(span)
}

fn placed(at: u32) -> usize {
    usize::from(at)
}

fn counted(at: usize) -> u64 {
    u64::from(at)
}

fn lettered(letter: char) -> u8 {
    u8::from(letter)
}

fn coded(letter: char) -> i64 {
    i64::from(letter)
}

fn cut_short(ratio: f32) -> i32 {
    i32::from(ratio)
}

fn turned(count: u32) -> u8 {
    count.into()
}

fn turned_to_a_float(length: i64) -> f64 {
    length.into()
}

fn main() {
    // all of these are there
    let wide = u64::from(7u32) + u64::from(true) + u64::from('a') + u64::from(u8::MAX);
    let exact = f64::from(7i32) + f64::from(0.5f32) + f64::from(false) + f64::from(u32::MAX);
    let single = f32::from(7i16) + f32::from(u16::MAX) + f32::from(true);
    let at = usize::from(7u16) + usize::from(7u8) + usize::from(true);
    let signed = i16::from(7u8) + i16::from(-7i8) + isize::from(7i16) as i16;
    let by_way_of: i128 = 7u64.into();
    let made_wide = made!(u64, 7u32);
    println!("{} {} {} {} {} {} {}", wide, exact, single, at, signed, by_way_of, made_wide);

    // and none of these
    let sounding = Sounding { fathoms: 90, casts: 3 };
    let shallow = u32::from(sounding.fathoms);
    let few = u8::from(sounding.casts);
    let twice = u64::from(u8::from(300u32));
    let through = std::primitive::u8::from(7u16);
    let bare = <u8>::from(7u16);
    let made_narrow = made!(i8, 7u8);
    let each: Vec<u8> = vec![1u32, 2].into_iter().map(|n| u8::from(n)).collect();
    let perhaps = Some(7u64).map(|n| u32::from(n + 1));
    let lent = u64::from(&7u32);
    let spelt = u32::from("7");
    let part = u8::from(2.5);
    let letter: i64 = 'a'.into();
    let place: usize = 7u32.into();
    let half: f32 = 0.5f64.into();
    println!("{} {} {} {} {} {}", shallow, few, twice, through, bare, made_narrow);
    println!("{:?} {:?} {} {} {} {} {} {}", each, perhaps, lent, spelt, part, letter, place, half);
    println!("{} {} {}", narrowed(1), of_the_other_sign(2), with_no_sign(3));
    println!("{} {} {}", measured(4), weighed(5), halved(0.5));
    println!("{} {} {} {}", placed(6), counted(7), lettered('a'), coded('b'));
    println!("{} {} {}", cut_short(0.5), turned(8), turned_to_a_float(9));
}
