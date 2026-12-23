// println! and format! in detail.

const LIMIT: u32 = 100;
const GREETING: &str = "hi";
static mut COUNTER: u32 = 0;
const PRIMES: [u32; 4] = [2, 3, 5, 7];

#[derive(Debug, Clone)]
struct Config {
    name: String,
    level: u8,
    ratio: f32,
    tags: Vec<String>,
    parent: Option<Box<Config>>,
}

fn next_id() -> u32 {
    unsafe {
        COUNTER += 1;
        COUNTER
    }
}

fn main() {
    // floats
    println!("{} {} {} {}", 1.0, 1.5, 0.1 + 0.2, 100.0 / 3.0);
    println!("{} {} {}", 1e21, 1e-7, 123456789.125);
    println!("{:?} {:?} {:?} {:?}", 1.0, 0.1 + 0.2, 1e21, 1e-7);
    println!("{:.2} {:.0} {:.3} {:8.2}|{:<8.2}|{:+.1}", 3.14159, 2.5, 1.0, 2.0, 2.0, 7.0);
    println!("{} {} {}", f64::MAX, f64::MIN_POSITIVE, f64::EPSILON);
    println!("{} {} {}", 1.0 / 0.0, -1.0 / 0.0, (0.0f64 / 0.0).is_nan());
    println!("{} {}", 2.0f32.sqrt(), 2.0f64.sqrt());
    println!("{} {} {}", 1.0f32 / 3.0, 16777217.0f32, 0.1f32 + 0.2f32);
    println!("{} {} {} {}", 2.5f64.floor(), 2.5f64.ceil(), 2.5f64.round(), -2.5f64.round());
    println!("{} {} {}", 7.9f64 as i32, -7.9f64 as i32, 300.0f64 as u8);
    println!("{} {}", (2.0f64).powi(10), (2.0f64).powf(0.5));
    println!("{} {} {}", 3.7f64.trunc(), 3.7f64.fract() > 0.69, 5.0f64.max(2.0));
    println!("{:e} {:e}", 1234.5, 0.00012);
    println!("{} {}", 1u8 as f32 / 3.0, 10i32 as f64 * 0.1);
    println!("{} {}", std::f64::consts::PI, (std::f64::consts::PI / 2.0).sin());

    // integers
    println!("{:5}|{:<5}|{:^5}|{:>5}|{:05}|{:+}", 42, 42, 42, 42, 42, 42);
    println!("{:x} {:X} {:#x} {:b} {:#b} {:o} {:08b}", 255, 255, 255, 5, 5, 8, 5);
    println!("{:x} {:b}", -1i8, -2i8);
    println!("{:*^9}|{:->6}|{:_<4}|", "mid", 1, 2);
    println!("{0} {1} {0} {name} {name:?}", "a", "b", name = "n");
    let width = 7;
    let value = 3;
    println!("{value} {value:>4} {width}");
    println!("{{literal}} {}%", 50);

    // strings and chars
    println!("{:?} {:?} {:?}", "quote\"d", 'c', "tab\there\n");
    println!("{:10}|{:>10}|{:.3}|", "left", "right", "truncate");
    println!("{:?} {:?}", '\'', "it's");

    // compound values
    println!("{:?} {:?} {:?}", (1, "a"), [1.5, 2.0], ((), (1,)));
    println!("{:?} {:?}", Some("x"), None::<i32>);
    let unit = ();
    println!("{:?}", unit);
    let ok: Result<u8, String> = Ok(1);
    println!("{:?} {:?}", ok, Err::<u8, String>("bad".to_string()));
    println!("{:?}", vec![Some(1), None]);
    println!("{:#?}", (1, vec!["a", "b"], Some(2.5)));

    let child = Config { name: "child".to_string(), level: 2, ratio: 0.5, tags: vec![], parent: None };
    let root = Config {
        name: "root".to_string(),
        level: 1,
        ratio: 1.25,
        tags: vec!["x".to_string(), "y".to_string()],
        parent: Some(Box::new(child.clone())),
    };
    println!("{:?}", child);
    println!("{:#?}", root);

    // consts and statics
    println!("{} {} {:?} {}", LIMIT, GREETING, PRIMES, PRIMES.iter().sum::<u32>());
    println!("{} {} {}", next_id(), next_id(), next_id());
    let mut local = PRIMES;
    local[0] = 99;
    println!("{:?} {:?}", local, PRIMES);

    // format! and friends
    let s = format!("{}-{}", "a", 1);
    let mut out = String::new();
    out += &s;
    out += "!";
    out.push_str(&format!("{:>3}", 7));
    println!("{} {}", out, out.len());
    println!("{}", 5.to_string() + &1.5.to_string() + &true.to_string() + &'c'.to_string());
    eprintln!("this goes to stderr");
    print!("no newline, ");
    print!("then {}\n", "one");
    println!();
    assert!(1 + 1 == 2);
    assert_eq!(s, "a-1");
    assert_ne!(s.len(), 0, "length was {}", s.len());
    println!("{}", i64::MAX as f64);
    println!("{}", u64::MAX);
    println!("{} {}", i8::MIN, -128i8 as u8);
}
