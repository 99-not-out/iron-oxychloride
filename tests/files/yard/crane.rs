use crate::quay;

#[derive(Default)]
pub struct Crane {
    lifts: u32,
}

impl Crane {
    pub fn lift(mut self, tonnes: u32) -> String {
        self.lifts += 1;
        format!("lift {}: {} tonnes over a quay of {} metres", self.lifts, tonnes, quay::length())
    }
}

pub fn lifting(tonnes: u32) -> bool {
    tonnes > 0
}
