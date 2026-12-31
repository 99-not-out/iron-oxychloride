// `hull` needs this crate, and helps to test it: the `Plank` that it makes is this one.
use plank::{Plank, Timber};

#[test]
fn what_is_built_is_of_planks() {
    let planks: Vec<Plank> = hull::build(&[(Timber::Oak, 2), (Timber::Pine, 5)]).unwrap();
    assert_eq!(planks[1].length(), 5);
    assert_eq!(plank::SAWN.load(std::sync::atomic::Ordering::SeqCst), 2);
}

// Tests are run in the directory of their package, wherever cargo was started.
#[test]
fn a_file_of_the_package_is_found_from_its_directory() {
    let manifest = std::fs::read_to_string("Cargo.toml").unwrap();
    assert!(manifest.contains("name = \"plank\""), "{manifest}");
    assert!(std::env::current_dir().unwrap().ends_with("plank"));
}
