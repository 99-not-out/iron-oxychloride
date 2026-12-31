mod common;

#[test]
fn from_outside() {
    assert_eq!(common::drawer().fits(6.0), (true, true));
}

#[test]
fn it_is_said_of_what_fails() {
    println!("measuring");
    assert_eq!(gauge::read(1, 2).0, (1, true));
}

mod deeper {
    #[test]
    #[should_panic(expected = "of drawers")]
    fn too_many() {
        panic!("{} of drawers", yard::versions().len());
    }
}
