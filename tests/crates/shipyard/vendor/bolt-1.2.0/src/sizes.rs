#[derive(Debug, Clone, Copy, PartialEq, PartialOrd)]
pub struct Size(pub u32);

pub fn name(size: u32) -> &'static str {
    match size {
        0...4 => "small",
        5...12 => "middling",
        _ => "large",
    }
}
