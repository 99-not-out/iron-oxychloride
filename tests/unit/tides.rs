// Tests beside the code they test: a tide table, and what is asked of it.
// `clrust test` runs them as `cargo test` would, and says the same of them.

pub fn range(high: f64, low: f64) -> f64 {
    if low > high {
        panic!("low water above high water: {low} > {high}");
    }
    high - low
}

pub fn slack(hours: &[u32]) -> Option<u32> {
    hours.iter().copied().min()
}

fn spring(range: f64) -> bool {
    // (a test in here is out of reach: it is compiled with the others, and never run)
    #[test]
    fn hidden_under_the_keel() {
        panic!("nobody runs this");
    }
    range > 4.0
}

// (only the tests want this one)
#[cfg(test)]
fn fathoms(metres: f64) -> f64 {
    metres / 1.8288
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_range_is_the_difference() {
        // what a test prints is kept back, unless the test fails
        println!("measuring from the quay");
        assert_eq!(range(5.5, 1.25), 4.25);
    }

    #[test]
    fn a_spring_tide_is_a_big_one() {
        assert!(spring(range(6.0, 0.5)));
        assert!(!spring(1.0), "a metre is no spring tide");
    }

    #[test]
    fn slack_water_is_the_first_hour() {
        println!("looking at three hours");
        assert_eq!(slack(&[9, 3, 15]), Some(4));
    }

    #[test]
    #[should_panic]
    fn low_water_above_high_water_is_refused() {
        range(1.0, 2.0);
    }

    #[test]
    #[should_panic(expected = "low water above high water")]
    fn and_says_why() {
        range(0.0, 0.5);
    }

    #[test]
    #[should_panic(expected = "the moon")]
    fn but_does_not_blame_the_moon() {
        range(0.0, 0.5);
    }

    #[test]
    #[should_panic]
    fn nothing_is_refused_here() {
        range(2.0, 1.0);
    }

    #[test]
    #[ignore]
    fn the_whole_year() {
        assert_eq!(range(0.0, 0.0), 1.0);
    }

    #[test]
    #[ignore = "the gauge is away for repair"]
    fn the_gauge_agrees() {
        assert!(spring(9.0), "nine metres is a spring tide anywhere");
    }

    #[test]
    #[ignore]
    #[should_panic(expected = "low water")]
    fn the_gauge_is_upside_down() {
        range(-3.0, 3.0);
    }

    #[test]
    fn in_fathoms() -> Result<(), String> {
        let deep = fathoms(18.288);
        if (deep - 10.0).abs() < 1e-9 { Ok(()) } else { Err(format!("{deep} fathoms")) }
    }

    #[test]
    fn a_wrong_answer_comes_back() -> Result<(), String> {
        eprintln!("asking the lead line");
        Err(String::from("no soundings were taken"))
    }

    #[derive(Debug)]
    enum Fault {
        Fouled { by: &'static str },
    }

    #[test]
    fn so_does_one_of_another_kind() -> Result<(), Fault> {
        let depth: u8 = 3;
        if depth > 5 { Ok(()) } else { Err(Fault::Fouled { by: "kelp" }) }
    }

    #[test]
    fn a_fault_inside_a_success() -> Result<Result<(), Fault>, String> {
        Ok(Err(Fault::Fouled { by: "an old mooring" }))
    }

    #[test]
    fn a_success_inside_a_success() -> Result<Result<(), Fault>, String> {
        Ok(Ok(()))
    }

    mod at_night {
        use crate::spring;

        #[test]
        fn a_neap_is_no_spring() {
            assert!(!spring(2.0));
        }

        #[test]
        fn an_overflow_is_a_panic() {
            let small: u8 = "250".parse().unwrap();
            let sum = small + small.min(10);
            assert_eq!(sum, 4);
        }

        #[test]
        fn a_message_of_its_own() {
            let knots = 7;
            assert!(knots < 5, "the ebb runs at {knots} knots");
        }
    }
}

#[test]
fn outside_any_module() {
    assert_ne!(range(3.0, 1.0), 0.0);
}

// (and nothing runs this)
fn main() {
    println!("the range today is {}", range(4.5, 0.5));
}
