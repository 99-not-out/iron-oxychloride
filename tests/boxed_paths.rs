//! A path, and a name of the system's, that are kept in a Box: no longer than
//! they are, and not to be added to.

use std::borrow::Cow;
use std::collections::HashMap;
use std::ffi::{OsStr, OsString};
use std::path::{Path, PathBuf};
use std::rc::Rc;

#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Chart {
    file: Box<Path>,
    kind: Box<OsStr>,
}

impl Chart {
    fn new(file: impl Into<Box<Path>>) -> Self {
        let file = file.into();
        let kind = file.extension().unwrap_or_default().into();
        Chart { file, kind }
    }
}

fn depth(path: &Path) -> usize {
    path.to_string_lossy().len()
}

fn main() {
    let path = PathBuf::from("charts/north/sill.txt");
    let boxed: Box<Path> = path.into_boxed_path();
    println!(
        "{} {:?} {}",
        boxed.display(),
        boxed.file_name(),
        depth(&boxed)
    );
    println!("{:?}", boxed);
    println!("{}", boxed.join("more").display());

    let chart = Chart::new(Path::new("a/b.chart"));
    let other = Chart::new(PathBuf::from("a/b.chart"));
    println!(
        "{:?} {} {}",
        chart,
        chart == other,
        chart.clone() < Chart::new(Path::new("a/c"))
    );

    // and back
    let mut again: PathBuf = boxed.clone().into_path_buf();
    again.push("x");
    println!("{}", again.display());
    println!("{}", PathBuf::from(boxed).display());

    let name = OsString::from("keel");
    let held: Box<OsStr> = name.into_boxed_os_str();
    println!("{:?} {} {:?}", held, held.len(), held.to_str());
    let mut longer = held.clone().into_os_string();
    longer.push("son");
    println!("{:?} {:?}", longer, OsString::from(held));

    let from_cow: Box<Path> = Cow::Borrowed(Path::new("lent")).into();
    println!("{}", from_cow.display());
    let mut sizes: HashMap<Box<Path>, u32> = HashMap::new();
    sizes.insert(from_cow, 3);
    println!(
        "{:?} {:?}",
        sizes.get(Path::new("lent")),
        sizes.get(Path::new("kept"))
    );
    let shared: Rc<Path> = Rc::from(Path::new("shared/by/two"));
    println!("{} {}", shared.display(), Rc::strong_count(&shared));
}
