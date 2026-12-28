// The types that a path names after a type of the library say what is in
// it: `Option::<u64>::Some(n)` is an Option<u64>, whatever `n` looks like,
// `Option::<u8>::None` is an Option<u8>, and so on for a `Result`, and for a
// type that is named by the whole of its path.

fn nothing<T>() -> Option<T> {
    Option::<T>::None
}

fn wrapped<T>(item: T) -> Option<T> {
    Option::<T>::Some(item)
}

fn refused<T>(why: &str) -> Result<T, String> {
    Result::<T, String>::Err(why.to_string())
}

fn main() {
    // a number too big for an i32, which it is not
    let far = Option::<u64>::Some(5_000_000_000);
    let below = Option::<i64>::Some(-5_000_000_000);
    let most = Option::<u64>::Some(18_446_744_073_709_551_615);
    println!("{:?} {:?} {:?}", far, below, most);
    println!("{}", far.unwrap() * 3);

    // the type shows in what the number does
    let narrow = Option::<u16>::Some(1);
    let byte = Option::<u8>::Some(200);
    println!("{} {:?}", narrow.unwrap().leading_zeros(), byte.map(|n| n.wrapping_add(100)));
    let none = Option::<u16>::None;
    println!("{:?} {}", none, none.unwrap_or(7).leading_zeros());
    println!("{:?} {}", Option::<String>::None, Option::<bool>::None.unwrap_or_default());

    // a Result names both
    let fine = Result::<u64, String>::Ok(6_000_000_000);
    let failed = Result::<u8, u64>::Err(7_000_000_000);
    let said = Result::<u16, String>::Err(String::from("no"));
    let half_said = Result::<_, String>::Ok(9u8);
    println!("{:?} {:?} {:?} {:?}", fine, failed, said, half_said);
    println!("{}", Result::<u16, String>::Ok(3).unwrap().leading_zeros());

    // by the whole of the path
    let long = std::option::Option::<u64>::Some(8_000_000_000);
    let long_none = std::option::Option::<u16>::None;
    let long_ok = std::result::Result::<u64, ()>::Ok(9_000_000_000);
    println!("{:?} {:?} {:?}", long, long_none, long_ok);

    // not called: a function that makes one
    let lifted: Vec<Option<u64>> = [1, 2].into_iter().map(Option::<u64>::Some).collect();
    let wrap = Option::<u16>::Some;
    let also = Some::<u16>;
    let pass = Result::<u16, String>::Ok;
    let fail = Result::<u8, u64>::Err;
    println!("{:?} {} {}", lifted, wrap(1).unwrap().leading_zeros(), also(3).unwrap().leading_zeros());
    println!("{} {:?}", pass(7).unwrap().leading_zeros(), fail(10_000_000_000));

    // and of a type that a function is written for
    println!("{:?} {:?}", nothing::<u8>(), wrapped(11_000_000_000u64));
    println!("{:?} {:?}", refused::<u8>("shut"), wrapped("text").map(|text| text.len()));

    // other types of the library, by the whole of the path: nothing but the
    // path says what these are of
    let sorted = std::collections::BTreeSet::<u8>::new();
    let row = std::vec::Vec::<u16>::new();
    let names = std::collections::HashMap::<u8, String>::new();
    let queue = std::collections::VecDeque::<i64>::with_capacity(2);
    println!("{:?} {:?} {:?} {:?}", sorted, row, names, queue);
    let counted = std::rc::Rc::<u64>::new(12_000_000_000);
    let boxed = std::boxed::Box::<u64>::new(13_000_000_000);
    let cell = std::cell::Cell::<u64>::new(14_000_000_000);
    println!("{} {} {}", counted, boxed, cell.get());
}
