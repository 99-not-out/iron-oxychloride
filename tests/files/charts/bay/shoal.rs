// (found by its name, and no `mod.rs`: `#[path]` is from the folder of this
// file all the same, but inside a module written here from that of its name)
#[path = "inner/rock.rs"]
mod same;
mod spit {
    #[path = "sand.rs"]
    pub mod sand;
}

pub fn describe() -> String {
    format!("{} {} {}", module_path!(), same::describe(), spit::sand::describe())
}
