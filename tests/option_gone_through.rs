// What an Option or a Result holds, gone through: one thing or none, which
// can be counted and taken from either end.

fn main() {
    let name = Some(String::from("yawl"));
    println!("{:?}", name.clone().into_iter().rev().collect::<Vec<_>>());
    println!(
        "{} {}",
        name.clone().into_iter().len(),
        None::<u8>.into_iter().len()
    );
    println!("{:?} {:?}", name.iter().rev().next(), name.iter().len());
    let mut once = name.into_iter();
    println!("{:?} {:?} {}", once.next_back(), once.next(), once.len());
    let found: Result<u32, String> = Ok(4);
    println!("{}", found.clone().into_iter().len());
    println!(
        "{:?}",
        found.into_iter().rev().map(|n| n + 1).collect::<Vec<_>>()
    );
    let lost: Result<u32, String> = Err(String::from("fog"));
    println!("{:?}", lost.into_iter().rev().next());
    let pair: Vec<u32> = Some(1).into_iter().chain(Some(2)).rev().collect();
    println!("{pair:?}");
}
