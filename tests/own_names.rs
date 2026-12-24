// A type of the program's own hides the standard library's type of the same
// name; written out in full, `std::path::Path` is still the library's.

use std::fmt;

#[derive(Debug, Clone, PartialEq)]
struct Path {
    hops: Vec<u32>,
}

impl Path {
    fn new(first: u32) -> Path {
        Path { hops: vec![first] }
    }

    fn join(&self, next: u32) -> Path {
        let mut longer = self.clone();
        longer.hops.push(next);
        longer
    }

    fn parent(&self) -> Option<Path> {
        if self.hops.len() < 2 {
            return None;
        }
        Some(Path { hops: self.hops[..self.hops.len() - 1].to_vec() })
    }
}

impl fmt::Display for Path {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        let hops: Vec<String> = self.hops.iter().map(|h| h.to_string()).collect();
        write!(f, "{}", hops.join(" > "))
    }
}

#[derive(Debug, Default, PartialEq)]
struct PathBuf(u8);

#[derive(Debug)]
enum OsString {
    Posix(&'static str),
    Other,
}

fn longest(routes: &[Path]) -> Option<&Path> {
    routes.iter().max_by_key(|route| route.hops.len())
}

fn main() {
    let short = Path::new(4);
    let long: Path = short.join(9).join(2);
    println!("{} | {} | {:?}", short, long, long.parent());
    println!("{:?} {:?}", short.parent(), longest(&[short.clone(), long.clone()]));
    println!("{:?} {}", PathBuf::default(), PathBuf(3) == PathBuf(3));
    println!("{:?} {:?}", OsString::Posix("sh"), OsString::Other);

    // the library's own are still there under their full names
    let real = std::path::Path::new("deck/hatch.cover");
    let owned: std::path::PathBuf = real.with_extension("lid");
    let text = std::ffi::OsString::from("bilge");
    println!("{:?} {:?} {}", real.file_name(), owned, real.join(&text).display());
    println!("{:?} {:?}", std::path::PathBuf::new(), std::path::Path::new("a/b").parent());
}
