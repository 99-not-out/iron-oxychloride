// Every method that a Result has here, called as a method, by its path, and
// handed over as a value; on a Result, on a reference to one and on a Box of
// one; with what is thrown away on the way dropped when Rust drops it.

use std::rc::Rc;

struct Squib(&'static str);

impl Drop for Squib {
    fn drop(&mut self) {
        println!("    squib {} spent", self.0);
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
struct Toll {
    pence: u32,
}

#[derive(Debug, Clone, PartialEq)]
enum Refusal {
    Closed,
    Short(u32),
}

fn asking() {
    let paid: Result<u32, Refusal> = Ok(30);
    let turned: Result<u32, Refusal> = Err(Refusal::Short(4));
    println!("{} {} {} {}", paid.is_ok(), paid.is_err(), turned.is_ok(), turned.is_err());
    println!("{} {}", paid.clone().is_ok_and(|n| n > 10), turned.clone().is_ok_and(|n| n > 10));
    println!(
        "{} {}",
        paid.clone().is_err_and(|why| why == Refusal::Closed),
        turned.clone().is_err_and(|why| why != Refusal::Closed)
    );
    println!("{} {}", Result::is_ok(&paid), Result::<u32, Refusal>::is_err(&turned));
    let behind = &paid;
    let boxed = Box::new(turned);
    println!("{} {} {:?}", behind.is_ok(), boxed.is_err(), behind.as_ref().unwrap());
}

fn taking_out() {
    let paid: Result<Toll, Refusal> = Ok(Toll { pence: 3 });
    let turned: Result<Toll, Refusal> = Err(Refusal::Closed);
    println!("{:?} {:?}", paid.clone().unwrap(), paid.clone().expect("a toll"));
    println!("{:?}", turned.clone().unwrap_err());
    println!(
        "{:?} {:?}",
        paid.clone().unwrap_or(Toll { pence: 9 }),
        turned.clone().unwrap_or(Toll { pence: 9 })
    );
    println!("{:?} {:?}", paid.clone().unwrap_or_default(), turned.clone().unwrap_or_default());
    println!(
        "{:?} {:?}",
        paid.clone().unwrap_or_else(|_| Toll { pence: 40 }),
        turned.clone().unwrap_or_else(|why| Toll { pence: if why == Refusal::Closed { 1 } else { 2 } })
    );
    println!("{:?}", Result::unwrap_or(turned.clone(), Toll { pence: 5 }));
    println!("{:?} {:?}", paid.clone().ok(), turned.clone().ok());
    println!("{:?} {:?}", paid.clone().err(), turned.clone().err());
    let every: Vec<u32> = vec![Ok::<u32, Refusal>(1), Ok(2)].into_iter().map(Result::unwrap).collect();
    println!("{:?}", every);
    let kept: Vec<Option<u32>> =
        vec![Ok(5), Err(Refusal::Closed)].into_iter().map(Result::ok).collect();
    println!("{:?}", kept);
    let spare = Ok::<Squib, Squib>(Squib("landed")).unwrap_or(Squib("unused"));
    println!("  kept {}", spare.0);
    let lone = Err::<Squib, Squib>(Squib("the error")).unwrap_or(Squib("fallback"));
    println!("  kept {}", lone.0);
    let made = Err::<Squib, Squib>(Squib("looked at")).unwrap_or_else(|squib| {
        println!("  making after {}", squib.0);
        Squib("made")
    });
    println!("  kept {}", made.0);
    let value = Ok::<Squib, Squib>(Squib("a value")).ok();
    println!("  ok kept {}", value.is_some());
    let none = Ok::<Squib, Squib>(Squib("not an error")).err();
    println!("  err kept {}", none.is_some());
}

fn changing() {
    let paid: Result<u32, Refusal> = Ok(6);
    let turned: Result<u32, Refusal> = Err(Refusal::Short(2));
    println!("{:?} {:?}", paid.clone().map(|n| n * 2), turned.clone().map(|n| n * 2));
    println!(
        "{:?} {:?}",
        paid.clone().map_err(|why| format!("{:?}!", why)),
        turned.clone().map_err(|why| format!("{:?}!", why))
    );
    println!("{} {}", paid.clone().map_or(0, |n| n + 1), turned.clone().map_or(0, |n| n + 1));
    println!(
        "{} {}",
        paid.clone().map_or_else(|_| 100, |n| n + 1),
        turned.clone().map_or_else(|why| if let Refusal::Short(by) = why { by } else { 0 }, |n| n + 1)
    );
    println!(
        "{:?} {:?} {:?}",
        paid.clone().and_then(|n| n.checked_sub(7).ok_or(Refusal::Short(7 - n))),
        paid.clone().and_then(|n| n.checked_sub(5).ok_or(Refusal::Closed)),
        turned.clone().and_then(|n| Ok::<u32, Refusal>(n + 1))
    );
    println!(
        "{:?} {:?}",
        paid.clone().or_else(|why| if why == Refusal::Closed { Ok(0) } else { Err("short") }),
        turned.clone().or_else(|why| if why == Refusal::Closed { Ok(0) } else { Err("short") })
    );
    let lengths = Result::map(Ok::<&str, Refusal>("quay"), str::len);
    println!("{:?}", lengths);
    let shown = Result::map_err(Err::<u8, u32>(404), |code| code.to_string());
    println!("{:?}", shown);
    let passed = Err::<u8, Squib>(Squib("carried through map")).map(|n| n + 1);
    println!("  map left {}", passed.is_err());
    let swapped = Ok::<Squib, u8>(Squib("carried through map_err")).map_err(|n| n + 1);
    println!("  map_err left {}", swapped.is_ok());
    let fallen = Err::<u8, Squib>(Squib("looked at by map_or")).map_or(7, |n| n + 1);
    println!("  map_or gave {}", fallen);
    let unused = Ok::<u8, u8>(1).map_or(Squib("default not wanted"), |_| Squib("made of the value"));
    println!("  map_or kept {}", unused.0);
    let asked = Err::<u8, Squib>(Squib("asked about")).is_ok_and(|n| n > 0);
    println!("  is_ok_and gave {}", asked);
    let other = Ok::<Squib, u8>(Squib("not an error to ask")).is_err_and(|n| n > 0);
    println!("  is_err_and gave {}", other);
}

fn views() {
    let name: Result<String, Refusal> = Ok(String::from("jetty"));
    let view: Result<&str, &Refusal> = name.as_deref();
    println!("{:?} {}", view, name.as_deref().map_or(0, |text| text.len()));
    let both: Result<&String, &Refusal> = name.as_ref();
    println!("{:?}", both.map(|text| text.len()));
    let row: Result<Vec<u8>, String> = Ok(vec![4, 5]);
    println!("{:?}", row.as_deref().map(|items| items.len()));
    let wrong: Result<Vec<u8>, String> = Err(String::from("no row"));
    println!("{:?} {:?}", wrong.as_deref(), wrong.as_ref().err().map(|text| text.len()));
    let boxed: Result<Box<Toll>, u8> = Ok(Box::new(Toll { pence: 8 }));
    println!("{:?}", boxed.as_deref().map(|toll| toll.pence));
    let shared: Result<Rc<String>, u8> = Ok(Rc::new(String::from("slip")));
    let inside: Result<&String, &u8> = shared.as_deref();
    println!("{:?}", inside.map(|text| text.len()));
    let lent = &name;
    println!("{:?} {:?}", lent.as_ref().ok(), lent.as_deref().unwrap_or("none"));
}

fn shapes() {
    let found: Result<Option<u8>, String> = Ok(Some(3));
    let absent: Result<Option<u8>, String> = Ok(None);
    let failed: Result<Option<u8>, String> = Err(String::from("lost"));
    println!("{:?} {:?} {:?}", found.transpose(), absent.transpose(), failed.transpose());
    let turned = Result::transpose(Ok::<Option<&str>, u8>(Some("mole")));
    println!("{:?}", turned);
    let all: Vec<Option<Result<u8, u8>>> =
        vec![Ok(Some(1)), Ok(None), Err(2)].into_iter().map(Result::transpose).collect();
    println!("{:?}", all);
}

// (in a body that is written for any type)
fn first_or<T: Clone + Default, E>(held: &Result<T, E>, spare: T) -> (T, T, bool) {
    let first = held.as_ref().ok().cloned().unwrap_or_default();
    let second = held.as_ref().map_or(spare, |value| value.clone());
    (first, second, held.as_ref().is_err())
}

fn shown<T, E: std::fmt::Debug>(held: Result<T, E>) -> Result<T, String> {
    held.map_err(|why| format!("{:?}", why))
}

fn longer<'a>(first: Result<&'a str, u8>, second: &'a str) -> &'a str {
    first.map_or(second, |text| if text.len() > second.len() { text } else { second })
}

fn main() {
    asking();
    taking_out();
    changing();
    views();
    shapes();
    println!("{:?}", first_or(&Ok::<u8, ()>(4), 9));
    println!("{:?}", first_or(&Err::<String, u8>(1), String::from("spare")));
    println!("{:?} {:?}", shown(Ok::<u8, Refusal>(1)), shown(Err::<u8, Refusal>(Refusal::Short(3))));
    println!("{} {}", longer(Ok("breakwater"), "pier"), longer(Err(1), "pier"));
}
