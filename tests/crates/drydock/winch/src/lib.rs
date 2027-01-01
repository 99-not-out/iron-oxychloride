pub const MADE_OF: &str = env!("WINCH_ROPE");

pub fn turns(teeth: u32) -> u32 {
    teeth / 42
}
