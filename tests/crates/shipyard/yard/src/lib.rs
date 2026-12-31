use bolt::Bolt;
use new_bolt::Fits;

#[cfg(feature = "crane")]
pub use crane::prelude as lifting;

/// Both kinds of bolt, side by side.
#[derive(Debug, Default)]
pub struct Drawer {
    pub old: Bolt,
    pub new: new_bolt::Bolt,
}

impl Drawer {
    pub fn fits(&self, hole: f64) -> (bool, bool) {
        (f64::from(self.old.size.0) <= hole, self.new.fits(&hole))
    }
}

#[cfg(feature = "steel")]
pub fn riveted(turns: u32) -> Vec<String> {
    rivet::all(&[rivet::Rivet, rivet::Rivet], Bolt::default().turn(turns))
}

#[cfg(not(feature = "steel"))]
pub fn riveted(turns: u32) -> Vec<String> {
    vec![format!("no rivets, {turns} turns")]
}

pub fn about() -> String {
    format!(
        "{} {} by {}: {}",
        env!("CARGO_PKG_NAME"),
        env!("CARGO_PKG_VERSION"),
        env!("CARGO_PKG_AUTHORS"),
        env!("CARGO_PKG_DESCRIPTION")
    )
}

pub fn versions() -> [&'static str; 2] {
    [bolt::VERSION, new_bolt::VERSION]
}

pub fn where_it_is() -> &'static str {
    module_path!()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bolt_fits() {
        assert_eq!(Drawer::default().fits(3.0), (false, true));
    }

    #[test]
    fn the_gauge_is_fine() {
        assert!(gauge::is_fine());
        assert!(gauge::read(Bolt::default(), Bolt::default()).0 .1);
    }

    #[test]
    fn others_are_not_tested() {
        assert!(!bolt::features().contains(&"test"));
    }
}
