use std::cell::OnceCell;

pub fn set(cell: &OnceCell<u8>) -> u8 {
    *cell.get_or_init(|| 7)
}
