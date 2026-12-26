// What a #[test] may stand on, and what the function under it may look like.
// Each of these is refused when the tests are built, and only then.

struct Kiln {
    cones: u8,
}

impl Kiln {
    #[test]
    fn fires_from_inside_the_impl() {
        assert!(true);
    }

    fn heat(&self) -> u32 {
        u32::from(self.cones) * 100
    }
}

#[test]
fn wants_a_kiln(kiln: Kiln) {
    assert_eq!(kiln.heat(), 600);
}

#[test]
fn counts_the_cones() -> u8 {
    6
}

#[test]
#[should_panic]
fn cracks_and_answers() -> Result<(), String> {
    Err(String::from("a crack in the glaze"))
}

#[test]
struct Glaze;

#[test]
pub fn of_any_clay<Clay>() {}

#[test]
mod shelf {}

#[test]
const CONES: u8 = 6;

trait Fired {
    #[test]
    fn in_a_trait(&self);

    fn cooled(&self) -> bool;
}

mod shed {
    #[test]
    use std::fmt::Debug;

    #[test]
    pub(crate) fn takes_two(wet: u8, dry: u8) {}

    #[test]
    fn answers_with_an_option() -> Option<()> {
        None
    }

    // (it is what is inside the Result that cannot be an outcome, and that is
    // what is named, however far in it is)
    #[test]
    fn counts_inside_a_result() -> Result<u8, String> {
        Ok(6)
    }

    #[test]
    fn doubts_inside_two() -> Result<Result<Option<()>, u8>, String> {
        Ok(Ok(None))
    }
}

// The rest are as they should be: nothing is said of them.

#[test]
fn a_result_in_a_result() -> Result<Result<(), u8>, String> {
    Ok(Ok(()))
}

#[test]
#[should_panic(expected = "glaze")]
fn cracks_and_says_nothing() {
    panic!("a crack in the glaze");
}

#[test]
fn with_a_lifetime_of_its_own<'kiln>() {}

#[test]
fn never_comes_back() -> ! {
    panic!("the kiln is still hot");
}

fn main() {}
