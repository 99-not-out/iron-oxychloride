// The paths that a variable of the environment has in it, with a `:` between.

use std::env;
use std::ffi::{OsStr, OsString};
use std::path::{Path, PathBuf};

fn first_with(name: &str, places: &OsStr) -> Option<PathBuf> {
    env::split_paths(places)
        .map(|place| place.join(name))
        .find(|path| path.starts_with("/b"))
}

fn main() {
    for text in ["/bin:/usr/bin", "", ":", "/a::/b:", "one"] {
        let places: Vec<PathBuf> = env::split_paths(text).collect();
        println!("{text:?} {places:?}");
        let again = env::join_paths(&places).unwrap();
        println!("{}", again == OsStr::new(text));
    }
    println!("{:?}", first_with("ls", OsStr::new("/a:/b:/b/c")));
    println!("{:?}", first_with("ls", OsStr::new("/a")));

    let joined: OsString = env::join_paths([Path::new("/x"), Path::new("y z")]).unwrap();
    println!("{joined:?}");
    println!("{:?}", env::join_paths(Vec::<PathBuf>::new()));
    let wrong = env::join_paths(["/fine", "/not:fine"]).unwrap_err();
    println!("{wrong} / {wrong:?}");

    env::set_var("HOME", "/home/someone");
    println!("{:?}", env::home_dir());
    println!("{}", env::home_dir().is_some_and(|home| home.is_absolute()));
}
