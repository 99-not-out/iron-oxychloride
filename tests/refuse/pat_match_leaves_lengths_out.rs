// A slice may be of any length, so a `match` on one has to take every
// length, and every element of each: what is left out rustc names with `_`
// for an element that may be anything and `..` for any number of them. An
// array has one length. A string and a floating-point number have no end of
// values, and nothing but an arm that takes anything covers them: `_` is
// what is missing. Every function here is refused once;
// pat_match_leaves_lengths_out.expected says where, and with what words.

const CALM: f64 = 0.0;
const HAIL: &str = "ahoy";

fn crew(names: &[u8]) -> u8 {
    match names {
        [] => 0,
        [one] => *one,
    }
}

fn convoy(ships: &[bool]) -> u8 {
    match ships {
        [first, ..] => *first as u8,
    }
}

fn flotilla(ships: &[bool]) -> u8 {
    match ships {
        [] => 0,
        [true, ..] => 1,
    }
}

fn rearguard(ships: &[bool]) -> u8 {
    match ships {
        [] => 0,
        [.., true] => 1,
    }
}

fn escort(ships: &[bool]) -> u8 {
    match ships {
        [] => 0,
        [_] => 1,
        [true, .., true] => 2,
    }
}

fn pair_or_more(ships: &[u8]) -> u8 {
    match ships {
        [_, _, ..] => 2,
        [] => 0,
    }
}

fn exactly(ships: &[u8]) -> u8 {
    match ships {
        [_, _, _] => 3,
    }
}

fn changed(ships: &mut [u8]) -> u8 {
    match ships {
        [] => 0,
        [only] => *only,
    }
}

fn perhaps(ships: Option<&[u8]>) -> u8 {
    match ships {
        None => 0,
        Some([]) => 1,
    }
}

fn with_flag(pair: (&[u8], bool)) -> u8 {
    match pair {
        ([], true) => 0,
        ([_, ..], _) => 1,
    }
}

fn watches(bells: [bool; 2]) -> u8 {
    match bells {
        [true, _] => 1,
    }
}

fn hands(count: [u8; 2]) -> u8 {
    match count {
        [0, _] => 1,
    }
}

fn masts(lit: [bool; 3]) -> u8 {
    match lit {
        [true, ..] => 1,
    }
}

fn sterns(lit: [bool; 3]) -> u8 {
    match lit {
        [.., true] => 1,
    }
}

fn lent_masts(heights: &[i32; 2]) -> u8 {
    match heights {
        [0..=i32::MAX, _] => 1,
    }
}

fn any_masts(lit: [u8; 3], late: bool) -> u8 {
    match lit {
        _ if late => 1,
    }
}

fn hail(word: &str) -> u8 {
    match word {
        "ahoy" => 1,
        "avast" => 2,
    }
}

fn hail_again(word: &str) -> u8 {
    match word {
        HAIL => 1,
    }
}

fn answer(pair: (&str, bool)) -> u8 {
    match pair {
        ("aye", true) => 1,
        (_, false) => 2,
    }
}

fn perhaps_hail(word: Option<&str>) -> u8 {
    match word {
        Some("ahoy") => 1,
        None => 0,
    }
}

fn wind(force: f64) -> u8 {
    match force {
        0.0 => 0,
        1.0..=4.0 => 1,
    }
}

fn still(force: f64) -> u8 {
    match force {
        CALM => 0,
    }
}

fn gust(pair: (f32, bool)) -> u8 {
    match pair {
        (1.5, true) => 1,
        (_, true) => 2,
    }
}

fn late_hail(word: &str, late: bool) -> u8 {
    match word {
        _ if late => 1,
    }
}

fn late_wind(force: f64, late: bool) -> u8 {
    match force {
        _ if late => 1,
    }
}

fn late_crew(names: &[u8], late: bool) -> u8 {
    match names {
        _ if late => 1,
    }
}

fn late_roll(names: Vec<u8>, late: bool) -> u8 {
    match names {
        _ if late => 1,
    }
}

fn late_name(name: String, late: bool) -> u8 {
    match name {
        _ if late => 1,
    }
}

fn late_box(weight: Box<u8>, late: bool) -> u8 {
    match weight {
        _ if late => 1,
    }
}

fn main() {
    println!("{}", crew(&[]));
    println!("{}", convoy(&[true]));
    println!("{}", flotilla(&[]));
    println!("{}", rearguard(&[]));
    println!("{}", escort(&[]));
    println!("{}", pair_or_more(&[]));
    println!("{}", exactly(&[1, 2, 3]));
    println!("{}", changed(&mut []));
    println!("{}", perhaps(None));
    println!("{}", with_flag((&[], true)));
    println!("{}", watches([true, true]));
    println!("{}", hands([0, 0]));
    println!("{}", masts([true, true, true]));
    println!("{}", sterns([true, true, true]));
    println!("{}", lent_masts(&[0, 0]));
    println!("{}", any_masts([0, 0, 0], true));
    println!("{}", hail("ahoy"));
    println!("{}", hail_again("ahoy"));
    println!("{}", answer(("aye", true)));
    println!("{}", perhaps_hail(None));
    println!("{}", wind(0.0));
    println!("{}", still(0.0));
    println!("{}", gust((1.5, true)));
    println!("{}", late_hail("ahoy", true));
    println!("{}", late_wind(0.0, true));
    println!("{}", late_crew(&[], true));
    println!("{}", late_roll(Vec::new(), true));
    println!("{}", late_name(String::new(), true));
    println!("{}", late_box(Box::new(1), true));
}
