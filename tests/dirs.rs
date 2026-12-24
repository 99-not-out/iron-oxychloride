// Directories: making them, listing them, moving things about in them.

use std::env;
use std::fs::{self, File};
use std::io::{self, ErrorKind, Write};
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

// The names in a directory, in order: the system lists them as it pleases.
fn names(dir: &Path) -> io::Result<Vec<String>> {
    let mut found = Vec::new();
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let mut name = entry.file_name().to_string_lossy().to_string();
        if entry.file_type()?.is_dir() {
            name.push('/');
        }
        found.push(name);
    }
    found.sort();
    Ok(found)
}

// Everything under a directory, with the size of each file.
fn walk(dir: &Path, depth: usize, out: &mut Vec<String>) -> io::Result<u64> {
    let mut entries: Vec<PathBuf> = Vec::new();
    for entry in fs::read_dir(dir)? {
        entries.push(entry?.path());
    }
    entries.sort();
    let mut total = 0;
    for path in entries {
        let name = path.file_name().unwrap().to_string_lossy().to_string();
        let meta = fs::symlink_metadata(&path)?;
        let pad = "  ".repeat(depth);
        if meta.file_type().is_symlink() {
            out.push(format!("{}{} -> {}", pad, name, fs::read_link(&path)?.display()));
        } else if meta.is_dir() {
            out.push(format!("{}{}/", pad, name));
            total += walk(&path, depth + 1, out)?;
        } else {
            out.push(format!("{}{} ({})", pad, name, meta.len()));
            total += meta.len();
        }
    }
    Ok(total)
}

fn kind_of<T>(result: io::Result<T>) -> String {
    match result {
        Ok(_) => String::from("ok"),
        Err(e) => format!("{:?}", e.kind()),
    }
}

// A file that holds the given lines, and how many bytes that came to.
fn put(path: &str, lines: &[&str]) -> io::Result<usize> {
    let mut file = File::create(path)?;
    let mut size = 0;
    for line in lines {
        writeln!(file, "{}", line)?;
        size += line.len() + 1;
    }
    Ok(size)
}

fn main() -> io::Result<()> {
    // one directory, then a chain of them
    fs::create_dir("locker")?;
    println!("again: {}", kind_of(fs::create_dir("locker")));
    println!("no parent: {}", kind_of(fs::create_dir("deck/aft/store")));
    fs::create_dir_all("deck/aft/store")?;
    fs::create_dir_all("deck/aft/store")?;
    fs::create_dir_all("deck/fore")?;
    println!("{:?}", names(Path::new("."))?);
    println!("{:?}", names(Path::new("deck"))?);

    // files in them
    put("locker/rope.txt", &["40 fathoms of hemp"])?;
    put("locker/tar.txt", &["two barrels"])?;
    put("deck/aft/store/biscuit.txt", &["weevils"])?;
    println!("{} bytes of manifest", put("manifest.txt", &["rope, tar", "biscuit"])?);
    println!("onto a file: {}", kind_of(fs::create_dir_all("manifest.txt")));
    println!("under a file: {}", kind_of(fs::create_dir_all("manifest.txt/hold")));
    println!("{:?}", names(Path::new("locker"))?);

    // what a path can tell
    let rope = Path::new("locker/rope.txt");
    println!("{} {} {}", rope.exists(), rope.is_file(), rope.is_dir());
    let locker = PathBuf::from("locker");
    println!("{} {} {}", locker.exists(), locker.is_file(), locker.is_dir());
    let ghost = Path::new("locker/ghost.txt");
    println!("{} {} {}", ghost.exists(), ghost.is_file(), ghost.is_dir());
    println!("{:?} {:?}", rope.try_exists()?, ghost.try_exists()?);
    println!("{:?} {:?}", fs::exists("deck")?, fs::exists("deck/nowhere")?);
    println!("{}", rope.metadata()?.len());
    println!("{}", kind_of(ghost.metadata()));
    let meta = fs::metadata("deck")?;
    println!("{} {} {:?}", meta.is_dir(), meta.is_file(), meta.file_type());
    println!("{:?}", rope.metadata()?.file_type());
    let kind = meta.file_type();
    let same = kind;
    println!("{} {}", kind.is_dir(), same.is_file());

    // copying, renaming, removing
    let copied = fs::copy("locker/rope.txt", "deck/fore/rope.txt")?;
    println!("copied {} bytes", copied);
    println!("{:?}", fs::read_to_string("deck/fore/rope.txt")?);
    println!("copy nothing: {}", kind_of(fs::copy("locker/ghost.txt", "x.txt")));
    println!("copy a directory: {}", kind_of(fs::copy("locker", "x.txt")));
    fs::rename("locker/tar.txt", "deck/fore/pitch.txt")?;
    fs::rename("deck/aft", "deck/stern")?;
    println!("rename nothing: {}", kind_of(fs::rename("locker/ghost.txt", "x.txt")));
    println!("{:?}", names(&locker)?);
    println!("{:?}", names(Path::new("deck"))?);
    println!("{:?}", names(Path::new("deck/fore"))?);

    // links
    symlink("rope.txt", "locker/line.txt")?;
    symlink("../deck/stern", "locker/stern")?;
    symlink("nothing.txt", "locker/dangling")?;
    fs::hard_link("manifest.txt", "locker/manifest-too.txt")?;
    let line = Path::new("locker/line.txt");
    println!("{} {} {}", line.is_symlink(), line.is_file(), line.exists());
    let dangling = Path::new("locker/dangling");
    println!("{} {} {}", dangling.is_symlink(), dangling.is_file(), dangling.exists());
    println!("{:?} {:?}", fs::read_link(line)?, line.read_link()?);
    println!("not a link: {}", kind_of(fs::read_link("locker/rope.txt")));
    println!("{}", fs::read_to_string("locker/line.txt")?.trim());
    println!("{:?}", fs::read_to_string("locker/manifest-too.txt")?);
    println!("{} {}", fs::metadata(line)?.is_file(), fs::symlink_metadata(line)?.is_file());
    println!("{}", kind_of(fs::metadata(dangling)));
    println!("{}", fs::symlink_metadata(dangling)?.file_type().is_symlink());
    println!("{:?}", names(Path::new("locker/stern/store"))?);

    // where things really are
    let here = fs::canonicalize(".")?;
    let real = fs::canonicalize("locker/stern/store/../store/biscuit.txt")?;
    println!("{} {}", here.is_absolute(), real.is_absolute());
    println!("{}", real.strip_prefix(&here).unwrap().display());
    println!("{}", line.canonicalize()?.strip_prefix(&here).unwrap().display());
    println!("{}", kind_of(fs::canonicalize("locker/ghost.txt")));
    println!("{} {}", env::current_dir()?.is_absolute(), env::temp_dir().is_absolute());
    println!("{}", fs::canonicalize(env::current_dir()?)? == here);

    // the whole tree
    let mut lines = Vec::new();
    let total = walk(Path::new("."), 0, &mut lines)?;
    for line in &lines {
        println!("{}", line);
    }
    println!("{} bytes in files", total);

    // entries, one by one
    let mut entries = Vec::new();
    for entry in Path::new("deck/fore").read_dir()? {
        entries.push(entry?);
    }
    entries.sort_by_key(|e| e.file_name());
    for entry in &entries {
        println!("{:?} {:?} {:?} {}", entry, entry.path(), entry.file_name(), entry.metadata()?.len());
    }
    let dirs = fs::read_dir("deck")?
        .filter_map(|entry| entry.ok())
        .filter(|entry| entry.path().is_dir())
        .count();
    println!("{} directories on deck", dirs);
    println!("list nothing: {}", kind_of(fs::read_dir("deck/nowhere")));
    println!("list a file: {}", kind_of(fs::read_dir("manifest.txt")));

    // taking it all apart
    println!("not empty: {}", kind_of(fs::remove_dir("locker")));
    println!("a directory: {}", fs::remove_file("deck/fore").is_err());
    println!("a file: {}", kind_of(fs::remove_dir("manifest.txt")));
    fs::remove_file("locker/dangling")?;
    fs::remove_file("locker/stern")?;
    println!("gone already: {}", kind_of(fs::remove_file("locker/dangling")));
    println!("{:?}", names(&locker)?);
    println!("{:?}", names(Path::new("deck/stern/store"))?);
    fs::remove_dir_all("locker")?;
    println!("{} {}", locker.exists(), Path::new("manifest.txt").exists());
    fs::remove_dir_all("deck")?;
    println!("nothing to remove: {}", kind_of(fs::remove_dir_all("deck")));
    fs::remove_file("manifest.txt")?;
    let left = names(Path::new("."))?;
    println!("{:?} {}", left, left.is_empty());

    // an error that says which kind it is
    match fs::read_dir("gone") {
        Err(e) if e.kind() == ErrorKind::NotFound => println!("no such directory: {}", e),
        Err(e) => println!("something else: {}", e),
        Ok(_) => println!("found it"),
    }
    Ok(())
}
