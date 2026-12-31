use sizes::Size;

macro_rules! bolt_of {
    ($size:expr) => {
        $crate::Bolt {
            size: $crate::sizes::Size($size),
            turns: 0,
        }
    };
}

#[derive(Debug, Clone, PartialEq)]
pub struct Bolt {
    pub size: Size,
    pub turns: u32,
}

impl Bolt {
    pub fn turn(mut self, by: u32) -> Self {
        self.turns += by;
        self
    }
}

impl Default for Bolt {
    fn default() -> Bolt {
        bolt_of!(6)
    }
}
