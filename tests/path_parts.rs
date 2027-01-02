// What a path is made of: its components, from either end, and what is left
// of the path between them.

use std::ffi::OsStr;
use std::path::{absolute, is_separator, Component, Components, Path, PathBuf};
use std::path::{MAIN_SEPARATOR, MAIN_SEPARATOR_STR};

fn told(part: Component<'_>) -> String {
    match part {
        Component::Prefix(_) => "a prefix".to_string(),
        Component::RootDir => "the root".to_string(),
        Component::CurDir => "here".to_string(),
        Component::ParentDir => "up".to_string(),
        Component::Normal(name) => format!("into {}", name.to_string_lossy()),
    }
}

// `a/./b/../c` is `a/c`, as far as the text of it goes.
fn tidied(path: &Path) -> PathBuf {
    let mut made = PathBuf::new();
    for part in path.components() {
        match part {
            Component::CurDir => {}
            Component::ParentDir => {
                made.pop();
            }
            other => made.push(other.as_os_str()),
        }
    }
    made
}

fn how_deep(mut parts: Components<'_>) -> usize {
    let mut deep = 0;
    while let Some(part) = parts.next() {
        if matches!(part, Component::Normal(_)) {
            deep += 1;
        }
    }
    deep
}

fn main() {
    for text in [
        "/usr/./lib//x.so/",
        "./a/../b",
        "..",
        "",
        "/",
        "a/b/.",
        "//x",
        "./.",
        "a./.b",
    ] {
        let path = Path::new(text);
        let parts: Vec<String> = path.components().map(told).collect();
        println!("{text:?}: {}", parts.join(", "));
        println!(
            "  backwards: {:?}",
            path.components().rev().collect::<Vec<_>>()
        );
        println!(
            "  tidied: {:?}, {} deep",
            tidied(path),
            how_deep(path.components())
        );
    }

    // what is left, when some have been taken
    let mut parts = Path::new("/srv//logs/./today/a.txt//").components();
    println!("{:?}", parts.as_path());
    for _ in 0..3 {
        println!("{:?} then {:?}", parts.next(), parts.as_path());
    }
    println!("{:?} then {:?}", parts.next_back(), parts.as_path());
    println!("{:?} then {:?}", parts.next_back(), parts.as_path());
    println!("{:?} {:?}", parts.next(), parts.next_back());

    // a copy goes its own way
    let mut one = Path::new("a/b/c").components();
    one.next();
    let other = one.clone();
    one.next();
    println!("{:?} {:?}", one.as_path(), other.as_path());

    // the parts are values as any other
    let mut sorted: Vec<Component> = Path::new("./x/../b/a").components().collect();
    sorted.push(Component::RootDir);
    sorted.sort();
    println!("{sorted:?}");
    println!("{}", Component::Normal(OsStr::new("a")) == sorted[3]);
    println!("{}", Component::CurDir < Component::ParentDir);
    let again: PathBuf = Path::new("/a//b/./c/").components().collect();
    println!("{}", again.display());
    let mut more = PathBuf::from("base");
    more.extend(Path::new("x/../y").components());
    println!("{}", more.display());
    println!(
        "{:?}",
        Path::new("top").join(Component::Normal(OsStr::new("leaf")))
    );
    let name: &OsStr = Component::ParentDir.as_ref();
    println!("{name:?} {:?}", Component::RootDir.as_os_str());

    // what goes between them
    println!(
        "{} {} {}",
        is_separator('/'),
        is_separator('\\'),
        is_separator('a')
    );
    println!("{MAIN_SEPARATOR} {MAIN_SEPARATOR_STR}");
    println!("{:?}", "a/b/c".split(is_separator).collect::<Vec<_>>());
    println!("{}", "x/y".starts_with(is_separator));

    // a path from the root, with nothing looked up
    println!("{:?}", absolute("/a/./b/../c//").unwrap());
    println!("{:?}", absolute("//a/b").unwrap());
    println!("{:?}", absolute("///a/b").unwrap());
    let here = std::env::current_dir().unwrap();
    println!("{}", absolute("x/./y/").unwrap() == here.join("x/y"));
    println!(
        "{}",
        absolute("x/y/")
            .unwrap()
            .to_str()
            .unwrap()
            .ends_with("x/y/")
    );
    println!(
        "{:?}",
        absolute("").map_err(|error| (error.kind(), error.to_string()))
    );
}
