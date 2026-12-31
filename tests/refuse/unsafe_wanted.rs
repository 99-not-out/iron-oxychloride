// What only `unsafe` code may do, done outside of it: to call a function that
// is `unsafe`, however it is come to, and to use a `static mut`.

static mut LAUNCHED: u32 = 0;
static mut CREW: [&str; 2] = ["Ada", "Bo"];

struct Rocket {
    fuel: u32,
}

impl Rocket {
    unsafe fn ignite(&mut self) -> u32 {
        self.fuel -= 1;
        self.fuel
    }

    unsafe fn on_the_pad(fuel: u32) -> Rocket {
        Rocket { fuel }
    }

    const fn weight(&self) -> u32 {
        self.fuel * 2
    }
}

trait Stage {
    unsafe fn drop_off(&self) -> u32;

    unsafe fn twice(&self) -> u32 {
        self.drop_off() * 2
    }
}

impl Stage for Rocket {
    unsafe fn drop_off(&self) -> u32 {
        count_down(self.fuel)
    }
}

/// Counts down from `from`, which may not be nought.
unsafe fn count_down(from: u32) -> u32 {
    // (an `unsafe fn` is `unsafe` code from end to end)
    LAUNCHED += 1;
    if from == 1 { 1 } else { count_down(from - 1) }
}

unsafe fn largest<T: PartialOrd + Copy>(of: &[T]) -> T {
    let mut largest = of[0];
    for &one in of {
        if one > largest {
            largest = one;
        }
    }
    largest
}

fn stages<S: Stage>(of: &S) -> u32 {
    of.twice()
}

fn boxed(of: Box<dyn Stage>) -> u32 {
    of.drop_off()
}

fn how_many() -> u32 {
    LAUNCHED
}

fn one_more() {
    LAUNCHED = 3;
    LAUNCHED += how_many();
}

fn who() -> &'static str {
    CREW[1]
}

fn through_a_name(by: unsafe fn(u32) -> u32) -> u32 {
    by(4) + by(5)
}

fn both_in_one(rocket: &mut Rocket) -> u32 {
    rocket.ignite() + count_down(rocket.weight())
}

fn in_a_closure() -> u32 {
    let late = |from| count_down(from);
    // (a closure in `unsafe` code is `unsafe` code, and what comes after is not)
    let fine = unsafe { move || count_down(2) + LAUNCHED };
    late(3) + fine()
}

fn in_a_function_of_its_own() -> u32 {
    unsafe {
        fn inner() -> u32 {
            count_down(7)
        }
        inner() + count_down(8)
    }
}

const LEFT: u32 = unsafe { std::mem::size_of::<Rocket>() as u32 };

fn main() {
    let mut rocket = Rocket::on_the_pad(9);
    println!("{} {LEFT}", largest(&[1, 2, 3]));
    let mut other = unsafe { Rocket::on_the_pad(8) };
    println!("{}", unsafe { rocket.ignite() + other.ignite() });
    println!("{} {}", stages(&rocket), Rocket::ignite(&mut other));
    println!("{}", if rocket.weight() > 3 { how_many() } else { LAUNCHED });
    match who() {
        "Bo" => one_more(),
        _ => unsafe { LAUNCHED = 0 },
    }
}
