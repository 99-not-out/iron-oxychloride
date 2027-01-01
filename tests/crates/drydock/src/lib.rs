//! A dock, which is as its build script found it.

include!(concat!(env!("OUT_DIR"), "/depths.rs"));

pub const SIGN: &str = include_str!(concat!(env!("OUT_DIR"), "/signs/gate.txt"));

pub mod found {
    pub fn said() -> Vec<&'static str> {
        let mut all = vec![];
        if cfg!(modern) {
            all.push("modern");
        }
        #[cfg(has_cells)]
        all.push("cells");
        #[cfg(has_portholes)]
        all.push("portholes");
        #[cfg(stopped)]
        all.push("stopped");
        #[cfg(berths = "3")]
        all.push("three berths");
        #[cfg(feature = "found")]
        all.push("a feature");
        all
    }
}

pub fn told() -> &'static str {
    env!("DRYDOCK_TOLD")
}

#[cfg(test)]
mod tests {
    #[test]
    fn the_script_was_here_first() {
        assert_eq!(super::gate() + super::sill(), 58);
        assert_eq!(super::found::said().len(), 4 + cfg!(has_portholes) as usize);
    }
}
