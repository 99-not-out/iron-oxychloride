// std::path: taking a path apart, putting one together, and handing one to a
// function that asks for anything path-like. Nothing here touches a disk.

use std::ffi::{OsStr, OsString};
use std::path::{Path, PathBuf};

fn or_dash(part: Option<&OsStr>) -> &str {
    match part {
        Some(text) => text.to_str().unwrap_or("?"),
        None => "-",
    }
}

fn anatomy(text: &str) {
    let path = Path::new(text);
    let parent = match path.parent() {
        Some(up) => format!("{:?}", up),
        None => String::from("-"),
    };
    println!(
        "{:<22} parent {:<14} name {:<12} stem {:<9} ext {:<4} {}{}",
        format!("{:?}", path),
        parent,
        or_dash(path.file_name()),
        or_dash(path.file_stem()),
        or_dash(path.extension()),
        if path.is_absolute() { "absolute" } else { "relative" },
        if path.has_root() == path.is_relative() { " ?" } else { "" }
    );
}

// anything that can be seen as a path
fn chart_name<P: AsRef<Path>>(chart: P) -> String {
    let path = chart.as_ref();
    match path.file_stem() {
        Some(stem) => format!("{} ({})", stem.to_str().unwrap(), path.display()),
        None => format!("no chart in {:?}", path),
    }
}

fn below<P>(root: P, leaf: &str) -> PathBuf
where
    P: AsRef<Path>,
{
    root.as_ref().join("charts").join(leaf)
}

fn deepest(path: &Path) -> usize {
    let mut depth = 0;
    let mut at = path;
    while let Some(up) = at.parent() {
        depth += 1;
        at = up;
    }
    depth
}

#[derive(Debug, Clone, PartialEq)]
struct Berth {
    log: PathBuf,
    spare: Option<PathBuf>,
}

fn main() {
    for text in [
        "charts/solent.kap",
        "/var/log/tide.log.gz",
        "notes",
        "/",
        "",
        "logs/",
        "a//b",
        "./rc",
        "../up",
        "dir/.hidden",
        "dir/name.",
        "..",
        ".",
        "a/./b",
        "a/b/..",
        "/usr//local/./bin/",
        ".profile.bak",
        "/etc",
    ] {
        anatomy(text);
    }

    // joining: an absolute path replaces what it is joined to
    for (base, more) in [
        ("charts", "solent.kap"),
        ("charts/", "solent.kap"),
        ("charts", "/etc/tides"),
        ("", "solent"),
        ("charts", ""),
        ("/", "x"),
        (".", "a/b"),
    ] {
        println!("{:?} + {:?} = {:?}", base, more, Path::new(base).join(more));
    }

    // a PathBuf grows and shrinks in place
    let mut log = PathBuf::new();
    println!("{:?} {}", log, log.as_os_str().is_empty());
    log.push("var");
    log.push("log");
    log.push("anchor.watch");
    let renamed = log.set_extension("old");
    println!("{} {}", log.display(), renamed);
    let stripped = log.set_extension("");
    println!("{} {}", log.display(), stripped);
    log.set_file_name("drag.txt");
    println!("{}", log.display());
    while log.pop() {
        print!("[{}]", log.display());
    }
    let emptied = log.pop();
    println!(" {:?} {}", log, emptied);
    log.push("/abs");
    log.push("more/");
    log.set_file_name("less");
    println!("{:?} {}", log, PathBuf::from("/").set_extension("x"));
    let mut bare = PathBuf::from("..");
    println!("{} {:?}", bare.set_extension("x"), bare);
    bare.set_file_name("here");
    println!("{:?}", bare);

    // copies with one part changed
    let chart = Path::new("charts/solent.kap");
    println!(
        "{:?} {:?} {:?} {:?}",
        chart.with_extension("bak"),
        chart.with_extension(""),
        chart.with_file_name("wight.kap"),
        Path::new("/").with_file_name("etc")
    );

    // whole parts, not letters
    let bin = Path::new("/usr/local/bin");
    println!(
        "{} {} {} {} {} {}",
        bin.starts_with("/usr/local"),
        bin.starts_with("/usr/loc"),
        bin.starts_with("usr"),
        bin.ends_with("local/bin"),
        bin.ends_with("ocal/bin"),
        bin.ends_with("/usr/local/bin")
    );

    // paths are compared part by part: how they were spelled does not matter
    println!(
        "{} {} {} {} {}",
        Path::new("a/b") == Path::new("a//b"),
        Path::new("a/b/") == Path::new("a/b"),
        Path::new("a/./b") == Path::new("a/b"),
        Path::new("./a") == Path::new("a"),
        PathBuf::from("a/b") != Path::new("a/c")
    );
    let mut found = vec![
        PathBuf::from("src/main.rs"),
        PathBuf::from("src.bak"),
        PathBuf::from("src"),
        PathBuf::from("src-old/x"),
        PathBuf::from("/src"),
        PathBuf::from("Src"),
    ];
    found.sort();
    println!("{:?}", found);
    println!(
        "{} {} {:?}",
        Path::new("src/main.rs") < Path::new("src.bak"),
        PathBuf::from("b") > PathBuf::from("a/z"),
        Path::new("a/b").cmp(Path::new("a/c"))
    );

    // from one kind of string to another
    let owned: PathBuf = "decks/fore".into();
    let from_string = PathBuf::from(String::from("decks/aft"));
    let borrowed: &Path = owned.as_path();
    let copy = borrowed.to_path_buf();
    let mut twin = owned.clone();
    twin.push("locker");
    println!("{:?} {:?} {:?} {:?} {:?}", owned, from_string, borrowed, copy, twin);
    println!("{:?} {:?}", owned.to_str(), Path::new("héllo wörld/naïve.txt").to_str());
    let name: &OsStr = OsStr::new("mizzen.sail");
    let kept: OsString = name.to_os_string();
    println!("{:?} {:?} {} {:?}", name, kept, name == "mizzen.sail", Path::new(name).extension());
    println!("{:?} {}", kept.to_str(), kept.len());
    println!("{:?}", kept.into_string());
    println!("[{:>14}] [{:<14}] [{}]", owned.display(), borrowed.display(), Path::new("a \"b\"\tc").display());
    println!("{:?} {:?}", Path::new("a \"b\"\tc"), PathBuf::from("søk/ñ"));

    // whatever is path-like
    println!("{}", chart_name("charts/solent.kap"));
    println!("{}", chart_name(String::from("lundy.kap")));
    println!("{}", chart_name(&owned));
    println!("{}", chart_name(owned.clone()));
    println!("{}", chart_name(Path::new("..")));
    println!("{}", chart_name(OsStr::new("needles.v2.kap")));
    println!("{:?} {:?}", below("/data", "a.kap"), below(&twin, "b.kap"));
    println!("{} {} {}", deepest(&twin), deepest(Path::new("/")), deepest(&from_string));

    // inside other values
    let berth = Berth { log: PathBuf::from("logs/7.txt"), spare: None };
    let mut next = berth.clone();
    next.spare = Some(next.log.with_extension("1"));
    println!("{:?} {:?} {}", berth, next, berth == next);
    println!("{:#?}", next);
}
