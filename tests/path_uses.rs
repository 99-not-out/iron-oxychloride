// Paths handed about: to functions that take `impl AsRef<..>`, through
// iterators, out of `mem::take`, and turned into the other kinds of string.

use std::ffi::{OsStr, OsString};
use std::mem;
use std::path::{Path, PathBuf, StripPrefixError};

// the function is handed a &Path, whatever it was called with
fn depth(place: impl AsRef<Path>) -> usize {
    place.as_ref().iter().count()
}

fn shout(word: impl AsRef<str>) -> String {
    word.as_ref().to_uppercase()
}

fn dotted(name: impl AsRef<OsStr>) -> bool {
    let name: &OsStr = name.as_ref();
    name.to_str().map_or(false, |text| text.starts_with('.'))
}

fn under<'a>(root: &Path, full: &'a Path) -> Result<&'a Path, StripPrefixError> {
    full.strip_prefix(root)
}

#[derive(Debug, Default)]
struct Mooring {
    chart: PathBuf,
    label: OsString,
    visits: u8,
}

fn main() {
    let quay = PathBuf::from("/harbour/east/quay");
    let slip = String::from("yard/slip");
    println!(
        "{} {} {} {} {}",
        depth("a/b/c"),
        depth(&slip),
        depth(slip.clone()),
        depth(&quay),
        depth(quay.as_path())
    );
    println!("{} {}", shout("avast"), shout(String::from("belay")));
    println!(
        "{} {} {} {}",
        dotted(".rc"),
        dotted(Path::new("rc")),
        dotted(OsString::from(".x")),
        dotted(String::from("y"))
    );

    // which view `as_ref` gives is whichever is asked for
    let as_path: &Path = slip.as_ref();
    let as_os: &OsStr = quay.as_ref();
    let as_bytes: &[u8] = "tide".as_ref();
    let as_text: &str = slip.as_ref();
    let back: &Path = as_os.as_ref();
    println!("{:?} {:?} {:?} {:?} {}", as_path, as_os, as_bytes, as_text, back == quay);

    // the functions that make paths, as values
    let berths: Vec<PathBuf> = ["b/2", "a/9", "b/10"].iter().map(PathBuf::from).collect();
    let longest = berths.iter().map(|p| p.as_os_str().len()).max();
    let names: Vec<&Path> = ["jib", "main"].iter().map(Path::new).collect();
    println!("{:?} {:?} {:?} {:?}", berths, longest, names, berths.iter().min());

    // one kind of string into another
    let os: OsString = "spar".into();
    let from_path: OsString = quay.clone().into();
    let from_os: PathBuf = os.clone().into();
    let from_ref: PathBuf = Path::new("keel").into();
    let mut grown = OsString::new();
    grown.push("fore");
    grown.push(Path::new("/aft"));
    grown.push(&os);
    println!("{:?} {:?} {:?} {:?} {:?} {}", os, from_path, from_os, from_ref, grown, grown.len());
    println!(
        "{} {} {:?} {:?}",
        quay.to_string_lossy(),
        os.to_string_lossy().len(),
        quay.clone().into_os_string(),
        PathBuf::from(&grown)
    );

    // a prefix taken off, or not there to take
    let east = Path::new("/harbour/east");
    match under(east, &quay) {
        Ok(rest) => println!("under: {:?}", rest),
        Err(e) => println!("not under: {}", e),
    }
    match under(Path::new("harbour"), &quay) {
        Ok(rest) => println!("under: {:?}", rest),
        Err(e) => println!("not under: {} / {:?}", e, e),
    }
    println!(
        "{:?} {:?} {:?}",
        Path::new("a/b/").strip_prefix("a"),
        Path::new("a/b").strip_prefix("a/b"),
        Path::new("a/b").strip_prefix("b").is_err()
    );
    let up: Vec<String> = quay.ancestors().map(|p| p.display().to_string()).collect();
    let parts: Vec<&OsStr> = Path::new("./x//y/../z").iter().collect();
    println!("{:?} {:?}", up, parts);

    // moved out, swapped, defaulted
    let mut here = Mooring::default();
    println!("{:?} {}", here, here.chart.as_os_str().is_empty());
    here.chart = quay.join("7");
    here.label.push("visitors");
    here.visits += 1;
    let was = mem::take(&mut here.chart);
    let mut other = PathBuf::from("elsewhere");
    println!("{:?} {:?}", was, here);
    here.chart.push("new");
    mem::swap(&mut here.chart, &mut other);
    let old = mem::replace(&mut other, PathBuf::from("x.y"));
    println!("{:?} {:?} {:?} {:?}", here.chart, other, old, other.extension());
    println!("{:?} {:?}", PathBuf::default(), OsString::default());

    let mut cleared = quay.clone();
    cleared.clear();
    println!("{:?} {:?} {}", cleared, quay, cleared == PathBuf::new());
}
