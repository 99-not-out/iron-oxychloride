// Each function that paths, files and the streams of std::io have, called as
// a method, by its path, and as a value.

use std::ffi::{OsStr, OsString};
use std::fs::{self, DirEntry, File, FileType, Metadata, OpenOptions};
use std::io::{self, BufRead, BufReader, BufWriter, Cursor, Error, ErrorKind, Read, Write};
use std::path::{Path, PathBuf};

struct Place {
    name: String,
}

impl AsRef<Path> for Place {
    fn as_ref(&self) -> &Path {
        Path::new(&self.name)
    }
}

fn paths() {
    let chart = Path::new("/charts/north/ebb.tar.gz");
    println!("{:?} {:?} {:?}", chart.parent(), chart.file_name(), chart.file_stem());
    println!("{:?} {:?} {}", chart.extension(), chart.to_str(), chart.to_string_lossy());
    println!("{} {} {}", chart.is_absolute(), chart.is_relative(), chart.has_root());
    println!("{:?} {:?}", chart.join("south"), chart.join(String::from("/a")).join(&PathBuf::from("b")));
    println!("{:?} {:?}", chart.with_file_name("flood"), chart.with_extension(OsStr::new("zip")));
    println!("{} {}", chart.starts_with("/charts"), chart.ends_with(Path::new("ebb.tar.gz")));
    println!("{:?} {:?}", chart.strip_prefix("/charts"), chart.strip_prefix("/tides").is_err());
    println!("{:?}", chart.iter().collect::<Vec<_>>());
    println!("{:?}", chart.ancestors().map(|at| at.display().to_string()).collect::<Vec<_>>());
    println!("{:?} {:?}", chart.as_os_str().len(), chart.to_path_buf() == chart);
    let mut own = PathBuf::new();
    own.push("charts");
    own.push(OsString::from("south"));
    println!("{} {:?}", own.display(), own.as_path());
    println!("{} {:?}", own.pop(), own);
    own.set_file_name("tides");
    println!("{} {:?}", own.set_extension("txt"), own);
    println!("{:?}", own.clone().into_os_string());
    own.clear();
    println!("{:?} {}", own, own.exists());
    println!("{:?}", ["a.x", "b.y"].map(Path::new).map(Path::extension));
    println!("{:?}", ["a", "b"].iter().map(PathBuf::from).map(|at| at.join("c")).collect::<Vec<_>>());
    println!("{:?}", Path::join(chart, Place { name: "bay".to_string() }));

    let text = OsStr::new("Neap");
    println!("{} {} {:?} {}", text.len(), text.is_empty(), text.to_str(), text.to_string_lossy());
    println!("{} {:?}", text.eq_ignore_ascii_case("nEAP"), text.to_os_string());
    let mut name = OsString::new();
    name.push("sp");
    name.push(OsStr::new("ring"));
    println!("{:?} {:?} {:?}", name, name.as_os_str().len(), name.clone().into_string());
    name.clear();
    println!("{:?}", name);
}

fn files(root: &Path) -> io::Result<()> {
    fs::create_dir(root)?;
    fs::create_dir_all(root.join("a/b"))?;
    let at = root.join("tide.txt");
    let place = Place { name: at.display().to_string() };
    fs::write(&at, "ebb\nflood\n")?;
    println!("{:?} {:?}", fs::read_to_string(&place)?, fs::read(place)?.len());
    println!("{} {:?}", fs::copy(&at, root.join("copy"))?, fs::exists(root.join("copy"))?);
    fs::rename(root.join("copy"), root.join("moved"))?;
    fs::hard_link(root.join("moved"), root.join("linked"))?;
    std::os::unix::fs::symlink("tide.txt", root.join("soft"))?;
    println!("{:?}", fs::read_link(root.join("soft"))?);
    println!("{:?}", root.join("soft").read_link()?);
    println!("{}", root.join("soft").symlink_metadata()?.is_symlink());
    println!("{} {}", root.join("soft").is_symlink(), root.join("soft").is_file());
    let facts: Metadata = fs::metadata(&at)?;
    println!("{} {} {} {}", facts.len(), facts.is_file(), facts.is_dir(), facts.is_symlink());
    let kind: FileType = facts.file_type();
    println!("{} {} {}", kind.is_file(), kind.is_dir(), kind.is_symlink());
    println!("{} {}", fs::symlink_metadata(&at)?.len(), at.metadata()?.len());
    let mut entries: Vec<DirEntry> = fs::read_dir(root)?.collect::<io::Result<Vec<_>>>()?;
    entries.sort_by_key(DirEntry::file_name);
    for entry in &entries {
        println!(
            "{:?} {} {} {}",
            entry.file_name(),
            entry.file_type()?.is_dir(),
            entry.metadata()?.is_symlink(),
            entry.path() == root.join(entry.file_name())
        );
    }
    println!("{}", root.read_dir()?.count());
    println!("{} {} {}", root.is_dir(), root.try_exists()?, root.canonicalize()?.is_absolute());
    println!("{}", fs::canonicalize(root)? == root.canonicalize()?);
    fs::remove_file(root.join("linked"))?;
    fs::remove_dir(root.join("a/b"))?;

    let mut file = File::create(&at)?;
    file.write_all(b"one\ntwo\n")?;
    file.sync_all()?;
    file.sync_data()?;
    file.set_len(4)?;
    println!("{}", file.metadata()?.len());
    drop(file);
    println!("{:?}", File::create_new(&at).map_err(|error| error.kind()).err());
    let mut more = OpenOptions::new().append(true).open(&at)?;
    more.write_all(b"three\n")?;
    let mut text = String::new();
    File::open(&at)?.read_to_string(&mut text)?;
    println!("{:?}", text);
    let mut both = File::options().read(true).write(true).create(true).truncate(true).open(&at)?;
    println!("{}", both.read_to_string(&mut text)?);
    println!("{:?}", OpenOptions::new().write(true).create_new(true).open(&at).is_err());
    println!("{:?}", ["tide.txt", "none"].map(|name| root.join(name)).map(File::open).map(|f| f.is_ok()));
    fs::remove_dir_all(root)?;
    println!("{}", root.exists());
    Ok(())
}

fn streams() -> io::Result<()> {
    let mut lines = BufReader::new("ebb\nflood\n".as_bytes());
    let mut line = String::new();
    lines.read_line(&mut line)?;
    println!("{:?} {:?}", line, lines.lines().collect::<io::Result<Vec<_>>>()?);
    let held = BufReader::with_capacity(16, Cursor::new(vec![1u8, 2, 3]));
    println!("{:?} {}", held.get_ref().get_ref(), held.get_ref().position());
    println!("{:?}", held.into_inner().into_inner());
    let mut kept = BufWriter::new(Vec::new());
    kept.write_all(b"tide")?;
    kept.flush()?;
    println!("{:?}", kept.get_ref().len());
    kept.get_mut().push(33);
    println!("{:?}", kept.into_inner().map_err(|_| ErrorKind::Other));
    let mut second = BufWriter::with_capacity(4, Vec::new());
    write!(second, "{}-{}", 1, 2)?;
    println!("{:?}", second.into_inner().unwrap());
    let mut cursor = Cursor::new(b"abcdef".to_vec());
    cursor.set_position(4);
    let mut rest = Vec::new();
    cursor.read_to_end(&mut rest)?;
    println!("{:?} {}", rest, cursor.position());
    cursor.get_mut().push(1);
    println!("{}", cursor.get_ref().len());
    let mut from = "from here".as_bytes();
    let mut to = Vec::new();
    println!("{} {:?}", io::copy(&mut from, &mut to)?, String::from_utf8(to));
    println!("{:?}", io::read_to_string("all of it".as_bytes())?);
    let mut out = io::stdout().lock();
    writeln!(out, "locked")?;
    println!("{}", io::copy(&mut "straight\n".as_bytes(), &mut io::stdout())?);
    writeln!(io::stderr().lock(), "aside")?;
    println!("{:?}", io::stdin().read_line(&mut line)?);
    println!("{:?}", io::stdin().lines().count());
    println!("{:?}", io::stdin().lock().lines().next().is_none());
    Ok(())
}

fn errors() {
    let error = Error::new(ErrorKind::InvalidData, "too deep");
    println!("{} {:?} {:?}", error, error.kind(), error.raw_os_error());
    let error = Error::other(String::from("adrift"));
    println!("{} {:?}", error, error.kind());
    let error = Error::other("x".parse::<u8>().unwrap_err());
    println!("{} {:?}", error, error.kind());
    let error = Error::from_raw_os_error(2);
    println!("{} {:?} {:?}", error, Error::kind(&error), error.raw_os_error());
    println!("{}", Error::last_os_error().raw_os_error().is_some());
}

fn main() -> io::Result<()> {
    paths();
    let root = std::env::temp_dir().join(format!("clrust-files-declared-{}", std::process::id()));
    files(&root)?;
    streams()?;
    errors();
    Ok(())
}
