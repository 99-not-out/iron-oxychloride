// A method of a built-in type can be named as a function and handed on:
// Result::is_ok, Option::unwrap, str::trim, Vec::len ...

fn count_where<T>(items: &[T], test: impl Fn(&T) -> bool) -> usize {
    items.iter().filter(|i| test(i)).count()
}

// twice what the gauge shows, which cannot be below nothing
fn gauge(reading: i32) -> Result<u16, String> {
    if reading < 0 {
        Err(format!("{} is below the scale", reading))
    } else {
        Ok(reading as u16 * 2)
    }
}

fn main() {
    let checked: Vec<Result<u16, String>> = [14, -3, 30, -8, 2].iter().map(|r| gauge(*r)).collect();

    // a method that borrows what it is called on: it is handed a reference to each item
    println!("{} sound, the first fault at {:?}",
             count_where(&checked, Result::is_ok),
             checked.iter().position(Result::is_err));

    // a method that takes what it is called on
    let sound: Vec<u16> = checked.iter().cloned().filter(Result::is_ok).map(Result::unwrap).collect();
    println!("{:?}", sound);
    let faults: Vec<String> = checked.iter().cloned().filter_map(Result::err).collect();
    println!("{:?}", faults);
    let before_any_fault: Vec<u16> = checked.iter().cloned().map_while(Result::ok).collect();
    println!("{:?}", before_any_fault);
    let last_fault = checked.iter().rev().cloned().find(Result::is_err).map(Result::unwrap_err);
    println!("{:?}", last_fault);

    let slots = vec![Some(3), None, Some(5)];
    println!("{} {}", slots.iter().all(Option::is_some), slots.iter().any(Option::is_none));
    let halves: (Vec<Option<i32>>, Vec<Option<i32>>) = slots.clone().into_iter().partition(Option::is_some);
    println!("{:?} {}", halves.0, halves.1.len());
    let present: Vec<i32> = halves.0.into_iter().map(Option::unwrap).collect();
    println!("{:?}", present);
    println!("{}", count_where(&slots, Option::is_some));
    println!("{:?}", slots.iter().map(Option::is_none).collect::<Vec<bool>>());

    // of String, str and Vec
    let names = vec![String::from("Idun"), String::from("Bragi"), String::from("Ull")];
    let lengths: Vec<usize> = names.iter().map(String::len).collect();
    println!("{:?}", lengths);
    let shouted: Vec<String> = names.iter().map(|n| n.as_str()).map(str::to_uppercase).collect();
    println!("{:?}", shouted);
    let trimmed: Vec<&str> = vec![" a ", "b  "].into_iter().map(str::trim).collect();
    println!("{:?}", trimmed);
    let rows = vec![vec![1, 2, 3], vec![], vec![4]];
    println!("{:?}", rows.iter().map(Vec::len).collect::<Vec<_>>());
    println!("{}", rows.into_iter().filter(Vec::is_empty).count());

    // called by that name, and kept in a variable
    let r: Result<u8, String> = Ok(4);
    println!("{} {}", Result::is_ok(&r), Option::is_none(&Some(1)));
    println!("{}", Option::unwrap_or(None, 9));
    let or_zero: fn(Option<u8>) -> u8 = Option::unwrap_or_default;
    println!("{} {}", or_zero(Some(6)), or_zero(None));
}
