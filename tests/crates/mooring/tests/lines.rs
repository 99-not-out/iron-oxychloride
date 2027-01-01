use rope::{Line, Strength};

#[test]
fn a_line_is_as_strong_as_its_strands() {
    assert_eq!(Line::new(vec![1u32, 2, 4]).strength(), 7 * rope::MADE_FOR);
}

#[test]
fn the_longest_of_none() {
    assert_eq!(Line::<u8>::new(vec![]).longest(), None);
}
