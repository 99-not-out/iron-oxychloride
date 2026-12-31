use plank::Weighs;

#[derive(Debug, Clone)]
pub struct Crate {
    what: &'static str,
    kilos: u32,
}

impl Crate {
    pub fn of(what: &'static str, kilos: u32) -> Crate {
        Crate { what, kilos }
    }
}

impl Weighs for Crate {
    fn weighs(&self) -> u32 {
        self.kilos
    }

    fn label(&self) -> String {
        format!("{} of {}", self.kilos, self.what)
    }
}

#[derive(Debug)]
pub struct Mast {
    #[allow(dead_code)]
    pub feet: u32,
}
