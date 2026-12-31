// What an Option and a Result can be asked and made into: looked at on the
// way, gone through, changed in place, taken apart.

#[derive(Debug, Clone, PartialEq, Default)]
struct Parcel {
    to: String,
    grams: u32,
}

struct Loud(&'static str);

impl Drop for Loud {
    fn drop(&mut self) {
        print!("[{}] ", self.0);
    }
}

fn weigh(text: &str) -> Result<u32, String> {
    text.parse::<u32>().map_err(|e| format!("{text:?}: {e}"))
}

fn main() {
    // ---- looked at on the way
    let mut seen = Vec::new();
    let doubled = Some(4)
        .inspect(|n| seen.push(*n))
        .map(|n| n * 2)
        .inspect(|n| seen.push(*n));
    let nothing: Option<i32> = None;
    println!(
        "{doubled:?} {seen:?} {:?}",
        nothing.inspect(|_| unreachable!())
    );
    let mut noted = String::new();
    let weighed: Vec<_> = ["12", "x"]
        .into_iter()
        .map(|t| weigh(t).inspect(|n| noted += &format!("<{n}>")))
        .collect();
    println!("{weighed:?} {noted}");
    let _ = weigh("y").inspect_err(|e| println!("wrong: {e}"));

    // ---- one or the other
    let good: Result<u8, &str> = Ok(1);
    let bad: Result<u8, &str> = Err("bad");
    println!(
        "{:?} {:?}",
        good.and(Ok::<char, &str>('c')),
        bad.and(Ok::<char, &str>('c'))
    );
    println!(
        "{:?} {:?} {:?}",
        good.or(Err::<u8, i32>(5)),
        bad.or(Err::<u8, i32>(5)),
        bad.or(Ok::<u8, i32>(2))
    );
    println!("{} {}", bad.expect_err("should fail"), good.is_ok());
    println!(
        "{} {}",
        good.map_or_default(|n| n + 1),
        bad.map_or_default(|n| n + 1)
    );
    println!(
        "{} {}",
        Some("abc").map_or_default(str::len),
        None::<&str>.map_or_default(str::len)
    );

    // ---- gone through
    println!(
        "{:?} {:?}",
        good.iter().collect::<Vec<_>>(),
        bad.iter().next()
    );
    let mut parcel = Some(Parcel {
        to: "Ann".into(),
        grams: 20,
    });
    for p in parcel.iter_mut() {
        p.grams += 5;
        p.to.push('a');
    }
    println!("{parcel:?}");
    let mut count = Some(1);
    for n in count.iter_mut() {
        *n += 1;
    }
    for n in &mut count {
        *n *= 10;
    }
    let mut result: Result<i32, String> = Ok(5);
    for n in result.iter_mut() {
        *n -= 1;
    }
    println!("{count:?} {result:?}");

    // ---- changed in place
    if let Ok(n) = result.as_mut() {
        *n = 40;
    }
    let mut failed: Result<i32, String> = Err("no".to_string());
    match failed.as_mut() {
        Ok(_) => unreachable!(),
        Err(e) => e.push_str(" way"),
    }
    println!("{result:?} {failed:?}");
    let mut words: Result<String, ()> = Ok("shout".to_string());
    if let Ok(text) = words.as_deref_mut() {
        text.make_ascii_uppercase();
    }
    println!("{words:?} {:?}", words.as_deref());
    let mut empty: Option<Parcel> = None;
    empty.get_or_insert_default().grams = 3;
    empty.get_or_insert_default().to.push('B');
    println!("{empty:?}");

    // ---- lent, and no longer
    let list = [3u8, 4];
    let first: Result<&u8, ()> = list.first().ok_or(());
    println!("{:?} {:?}", first.copied(), first.cloned());
    let mut number = 7;
    let lent: Result<&mut i32, ()> = Ok(&mut number);
    println!("{:?}", lent.copied());

    // ---- taken apart
    println!(
        "{:?} {:?}",
        Some((1, "one")).unzip(),
        None::<(u8, char)>.unzip()
    );
    println!("{:?} {:?}", Some(5).as_slice(), None::<u8>.as_slice());
    let nested: Result<Result<u8, String>, String> = Ok(Err("inner".into()));
    println!("{:?}", nested.flatten());

    // ---- what is not wanted is dropped
    let kept = Ok::<Loud, Loud>(Loud("a")).or(Err::<Loud, u8>(1));
    println!("or");
    let other = kept.and(Ok::<Loud, u8>(Loud("b")));
    println!("and");
    drop(other.inspect(|l| print!("({}) ", l.0)));
    println!();
    let two = Some((Loud("c"), Loud("d"))).unzip();
    drop(two.1);
    println!("half");
    drop(two.0);
    println!();

    // ---- the next, if it is the one that is looked for
    let mut chars = "aab1".chars().peekable();
    let mut run = 0;
    while chars.next_if_eq(&'a').is_some() {
        run += 1;
    }
    println!("{run} {:?} {:?}", chars.next_if_eq(&'c'), chars.next());
    let mut rest = [1, 2, 3].into_iter().peekable();
    if let Some(n) = rest.peek_mut() {
        *n += 100;
    }
    println!(
        "{:?} {:?}",
        rest.next_if(|n| *n > 100),
        rest.peek_mut().map(|n| std::mem::replace(n, 9))
    );
    println!(
        "{:?} {:?}",
        rest.collect::<Vec<_>>(),
        std::iter::empty::<u8>().peekable().peek_mut()
    );
}
