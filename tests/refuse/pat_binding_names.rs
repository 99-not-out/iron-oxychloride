// The names that a pattern binds. Every alternative of a `|` has to bind the
// same ones (E0408): a name that one of them leaves out has nothing in it on
// that way through, and what uses it is told so as well (E0381). And a
// pattern binds a name once (E0416), as the parameters of a function do
// between them (E0415).

struct Bearing {
    degrees: u16,
    minutes: u16,
}

enum Sighting {
    Sail(u8),
    Smoke(u8, u8),
    Nothing,
}

fn left_out_of_one(seen: Option<u8>) -> u8 {
    match seen {
        Some(count) | None => count,
    }
}

fn left_out_of_the_first(seen: Option<u8>) -> u8 {
    match seen {
        None | Some(count) => count + count,
    }
}

// never used: there is only the pattern to complain of
fn left_out_and_unused(seen: Option<u8>) -> u8 {
    match seen {
        None | Some(_count) => 1,
    }
}

fn each_has_its_own(report: Result<u8, u8>) -> u8 {
    match report {
        Ok(good) | Err(bad) => good + bad,
    }
}

fn one_of_three(sighting: Sighting) -> u8 {
    match sighting {
        Sighting::Sail(miles) | Sighting::Smoke(miles, height) | Sighting::Nothing => 0,
    }
}

fn further_in(seen: Option<Result<u8, u8>>) -> u8 {
    match seen {
        Some(Ok(miles) | Err(_)) => miles,
        None => 0,
    }
}

fn in_an_if(seen: Option<u8>) -> u8 {
    if let Some(count) | None = seen {
        return count;
    }
    0
}

fn in_a_let(seen: Option<u8>) -> u8 {
    let (Some(count) | None) = seen;
    count
}

fn asked_before_it_is_taken(seen: Option<u8>) -> u8 {
    match seen {
        Some(count) | None if count > 2 => 1,
        _ => 0,
    }
}

fn on_one_way_through(seen: Option<u8>, near: bool) -> u8 {
    match seen {
        None | Some(count) => {
            if near {
                count
            } else {
                count + 1
            }
        }
    }
}

fn said_aloud(seen: Option<u8>) {
    match seen {
        None | Some(count) => println!("{count} in sight"),
    }
}

fn twice_in_a_tuple(pair: (u8, u8)) -> u8 {
    let (watch, watch) = pair;
    watch
}

fn twice_in_a_struct(bearing: Bearing) -> u16 {
    let Bearing { degrees: angle, minutes: angle } = bearing;
    angle
}

fn twice_in_an_array(bells: [u8; 3]) -> u8 {
    let [first, _, first] = bells;
    first
}

fn the_whole_and_a_part(seen: Option<u8>) -> u8 {
    match seen {
        count @ Some(count) => 1,
        None => 0,
    }
}

fn twice_in_a_loop(pairs: Vec<(u8, u8)>) -> u8 {
    let mut total = 0;
    for (mast, mast) in pairs {
        total += mast;
    }
    total
}

fn twice_in_an_arm(sighting: Sighting) -> u8 {
    match sighting {
        Sighting::Smoke(miles, miles) => miles,
        _ => 0,
    }
}

fn two_parameters(lookout: u8, lookout: u8) -> u8 {
    lookout
}

fn a_parameter_and_a_part((port, starboard): (u8, u8), port: u8) -> u8 {
    port + starboard
}

fn in_a_closure() -> u8 {
    let relieve = |hand: u8, hand: u8| hand;
    relieve(1, 2)
}

fn main() {
    println!("{}", left_out_of_one(Some(2)));
    println!("{}", left_out_of_the_first(None));
    println!("{}", left_out_and_unused(None));
    println!("{}", each_has_its_own(Ok(1)));
    println!("{}", one_of_three(Sighting::Sail(3)));
    println!("{}", one_of_three(Sighting::Smoke(3, 1)));
    println!("{}", one_of_three(Sighting::Nothing));
    println!("{}", further_in(Some(Err(4))));
    println!("{}", in_an_if(Some(5)));
    println!("{}", in_a_let(None));
    println!("{}", asked_before_it_is_taken(Some(3)));
    println!("{}", on_one_way_through(Some(1), true));
    said_aloud(Some(6));
    println!("{}", twice_in_a_tuple((1, 2)));
    println!("{}", twice_in_a_struct(Bearing { degrees: 90, minutes: 30 }));
    println!("{}", twice_in_an_array([1, 2, 3]));
    println!("{}", the_whole_and_a_part(Some(7)));
    println!("{}", twice_in_a_loop(vec![(1, 2)]));
    println!("{}", twice_in_an_arm(Sighting::Smoke(1, 2)));
    println!("{}", two_parameters(1, 2));
    println!("{}", a_parameter_and_a_part((1, 2), 3));
    println!("{}", in_a_closure());
}
