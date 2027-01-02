// A `ref mut` in a pattern is a reference to the very place that was matched,
// also where there is no more in it than a number or the name of a variant.

#[derive(Clone, Copy, Debug, PartialEq)]
enum Light {
    Red,
    Green,
    Blinking(u8),
}

#[derive(Debug)]
struct Crossing {
    cars: u32,
    light: Light,
    lanes: Vec<u32>,
    wait: (f64, bool),
    beside: Option<Box<Crossing>>,
    name: &'static str,
}

fn crossing(cars: u32) -> Crossing {
    Crossing {
        cars,
        light: Light::Red,
        lanes: vec![1, 2, 3],
        wait: (1.5, false),
        beside: None,
        name: "north",
    }
}

fn busier(at: &mut Crossing) {
    match at.cars {
        ref mut cars if *cars < 10 => *cars += 10,
        ref mut cars => *cars -= 1,
    }
    match at.light {
        Light::Green => {}
        ref mut light => *light = Light::Green,
    }
    let ref mut first = at.lanes[0];
    *first *= 7;
    if let ref mut all @ 2..=5 = at.lanes[1] {
        *all = 50;
    }
    match at.wait {
        (ref mut long, ref mut asked) => {
            *long += 0.5;
            *asked = !*asked;
        }
    }
    match at.name {
        ref mut name => *name = "south",
    }
}

fn through(number: &mut i64) -> i64 {
    match *number {
        ref mut n => *n += 1,
    }
    let ref mut n = *number;
    *n *= 2;
    *number
}

fn with_room(at: &mut Crossing) -> bool {
    let ref mut cars @ 0..=12 = at.cars else {
        return false;
    };
    *cars += 1;
    true
}

fn main() {
    let mut at = crossing(11);
    println!(
        "{} {} {}",
        with_room(&mut at),
        with_room(&mut at),
        with_room(&mut at)
    );
    println!("{}", at.cars);
    let mut at = crossing(3);
    busier(&mut at);
    println!("{at:?}");
    busier(&mut at);
    println!("{} {:?} {:?}", at.cars, at.lanes, at.wait);

    at.beside = Some(Box::new(crossing(20)));
    if let Some(ref mut beside) = at.beside {
        match beside.cars {
            ref mut cars => *cars += 1,
        }
        busier(beside);
        println!("{} {:?}", beside.cars, beside.light);
    }

    // which element it is, is asked once
    let mut asked = 0;
    let mut which = || {
        asked += 1;
        asked
    };
    match at.lanes[which()] {
        ref mut lane => {
            *lane += 1;
            *lane += 1;
        }
    }
    println!("{:?} {asked}", at.lanes);

    let mut light = Light::Blinking(1);
    while let ref mut now @ Light::Blinking(_) = light {
        *now = match *now {
            Light::Blinking(n) if n < 4 => Light::Blinking(n + 1),
            _ => Light::Red,
        };
    }
    println!("{light:?}");

    let mut number = 5;
    println!("{} {number}", through(&mut number.clone()));
    println!("{}", through(&mut number));
    let mut row = [1, 2, 3];
    for i in 0..3 {
        let ref mut one = row[i];
        *one += i;
    }
    let mut boxed = Box::new('a');
    match *boxed {
        ref mut c => *c = 'z',
    }
    println!("{number} {row:?} {boxed}");
}
