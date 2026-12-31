// A package with no library has tests in `tests` all the same.
#[test]
fn from_one() {
    assert_eq!(sand::scoop().0, 1);
}
