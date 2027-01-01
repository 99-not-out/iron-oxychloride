#[test]
fn a_test_outside_has_them_too() {
    assert_eq!(drydock::DEPTHS.len(), 3);
    assert!(cfg!(berths = "3"));
    assert!(env!("DRYDOCK_TOLD").starts_with("drydock|"));
}
