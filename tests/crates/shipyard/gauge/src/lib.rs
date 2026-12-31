#[derive(Debug)]
pub struct Reading<T>(pub T);

pub fn read<T: PartialEq>(a: T, b: T) -> Reading<(T, bool)> {
    let same = a == b;
    Reading((a, same))
}

pub fn is_fine() -> bool {
    bolt::features().contains(&"fine")
}
