// `hull` needs this crate, and helps to test it: the `Plank` that it makes is this one.
use plank::{Plank, Timber};

#[test]
fn what_is_built_is_of_planks() {
    let planks: Vec<Plank> = hull::build(&[(Timber::Oak, 2), (Timber::Pine, 5)]).unwrap();
    assert_eq!(planks[1].length(), 5);
    assert_eq!(plank::SAWN.load(std::sync::atomic::Ordering::SeqCst), 2);
}
