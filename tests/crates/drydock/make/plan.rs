//! What is found out, and written, before `drydock` is compiled.

use std::env;
use std::fmt::Write;
use std::fs;
use std::path::{Path, PathBuf};

mod soundings;

fn said(name: &str) -> String {
    env::var(name).unwrap_or_else(|_| format!("no {name}"))
}

fn main() {
    println!("cargo:rerun-if-changed=data/tides.txt");
    println!("cargo::rustc-check-cfg=cfg(modern, has_cells, has_portholes, stopped)");
    println!("what begins otherwise is for whoever reads the log");

    let rustc = gantry::Rustc::of_cargo();
    if rustc.minor().is_some_and(|minor| minor >= 80) {
        println!("cargo:rustc-cfg=modern");
    }
    for (name, file) in [
        ("has_cells", "make/probe/cells.rs"),
        ("has_portholes", "make/probe/portholes.rs"),
        ("stopped", "make/probe/stopped.rs"),
    ] {
        if rustc.takes_file(file) {
            println!("cargo:rustc-cfg={name}");
        }
    }
    let typed = rustc.takes("pub fn f() -> std::num::NonZeroU8 { std::num::NonZeroU8::MIN }");
    let absent = rustc.takes("pub fn f() -> u8 { std::num::no_such_thing() }");
    println!("cargo:rustc-env=DRYDOCK_ASKED={typed} {absent}");

    let out = PathBuf::from(env::var_os("OUT_DIR").expect("cargo says where"));
    let depths = soundings::read(Path::new("data/tides.txt"));
    let mut table = String::from("pub const DEPTHS: &[(&str, u32)] = &[\n");
    for (place, depth) in &depths {
        writeln!(table, "    ({place:?}, {depth}),").unwrap();
    }
    table.push_str("];\n");
    for (place, depth) in &depths {
        write!(
            table,
            "/// {depth} feet.\npub fn {place}() -> u32 {{ {depth} }}\n"
        )
        .unwrap();
    }
    fs::write(out.join("depths.rs"), table).unwrap();
    fs::create_dir_all(out.join("signs")).unwrap();
    fs::write(out.join("signs/gate.txt"), "KEEP CLEAR\n").unwrap();

    println!("cargo::rustc-cfg=berths=\"{}\"", depths.len());
    println!("cargo:rustc-cfg=feature=\"found\"");
    let told = [
        said("CARGO_PKG_NAME"),
        said("CARGO_PKG_VERSION_MINOR"),
        said("CARGO_FEATURE_LAMPS"),
        said("CARGO_FEATURE_DEEP_WATER"),
        said("CARGO_CFG_TARGET_POINTER_WIDTH"),
        said("CARGO_CFG_FEATURE"),
        format!("{}", cfg!(feature = "deep-water")),
        format!("{}", env::var_os("CARGO_CFG_UNIX").is_some() == cfg!(unix)),
        format!("{}", said("TARGET") == said("HOST")),
        format!(
            "{}",
            said("TARGET").starts_with(&said("CARGO_CFG_TARGET_ARCH"))
        ),
        format!(
            "{} {} {}",
            said("PROFILE"),
            said("OPT_LEVEL"),
            said("DEBUG")
        ),
        format!("{}", said("NUM_JOBS").parse::<u32>().is_ok()),
        format!(
            "{}",
            env::current_dir().unwrap() == Path::new(&said("CARGO_MANIFEST_DIR"))
        ),
        said("DEP_CABLE_TEETH"),
        said("DEP_CABLE_ROPE_KIND"),
        env!("CARGO_PKG_NAME").to_uppercase(),
    ];
    println!("cargo:rustc-env=DRYDOCK_TOLD={}", told.join("|"));
}
