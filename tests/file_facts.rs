// What the system knows of a file besides its size: when it was written, what
// number it has and on what disk, and what kind of thing it is.

use std::fs::{self, File, Metadata};
use std::io::{self, IsTerminal, Write};
use std::os::unix::fs::{symlink, DirEntryExt, FileTypeExt, MetadataExt};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn same_file(one: &Path, other: &Path) -> io::Result<bool> {
    let (one, other) = (fs::metadata(one)?, fs::metadata(other)?);
    Ok((one.dev(), one.ino()) == (other.dev(), other.ino()))
}

// The newest first, by whichever time is asked for.
fn newest<F>(dir: &Path, when: F) -> io::Result<Vec<String>>
where
    F: Fn(&Metadata) -> io::Result<SystemTime>,
{
    let mut found = vec![];
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        found.push((
            when(&entry.metadata()?)?,
            entry.file_name().to_string_lossy().into_owned(),
        ));
    }
    found.sort_by(|a, b| b.cmp(a));
    Ok(found.into_iter().map(|(_, name)| name).collect())
}

fn main() -> io::Result<()> {
    let dir: PathBuf = std::env::temp_dir().join(format!("facts-{}", std::process::id()));
    fs::create_dir_all(&dir)?;
    let before = SystemTime::now();
    let (first, second) = (dir.join("first"), dir.join("second"));
    fs::write(&first, "0123456789")?;
    std::thread::sleep(Duration::from_millis(15));
    fs::write(&second, "01234")?;
    let after = SystemTime::now();

    let one = fs::metadata(&first)?;
    let two = File::open(&second)?.metadata()?;
    let slack = Duration::from_millis(10);
    for about in [&one, &two] {
        let written = about.modified()?;
        println!("{} {}", written + slack >= before, written <= after + slack);
        println!("{}", about.accessed()? + slack >= before);
        println!("{}", about.created()? <= after + slack);
    }
    println!("{}", one.modified()? < two.modified()?);
    println!(
        "{}",
        two.modified()?.duration_since(one.modified()?).unwrap() < Duration::from_secs(5)
    );
    println!("{:?}", newest(&dir, |about| about.modified())?);
    println!("{:?}", newest(&dir, Metadata::modified)?);

    // the numbers that the system has for it
    let since = one.modified()?.duration_since(UNIX_EPOCH).unwrap();
    println!("{}", one.mtime() as u64 == since.as_secs());
    println!("{}", one.mtime_nsec() as u32 == since.subsec_nanos());
    println!("{} {}", one.atime() > 0, one.ctime() >= one.mtime());
    println!("{} {} {:o}", one.size(), one.nlink(), one.mode() & 0o170000);
    println!("{} {}", one.uid() == two.uid(), one.gid() == two.gid());
    println!("{} {}", one.blksize() > 0, one.blocks() > 0);

    // two names of one file, and a link to it
    let (again, link) = (dir.join("again"), dir.join("link"));
    fs::hard_link(&first, &again)?;
    symlink(&first, &link)?;
    println!(
        "{} {}",
        same_file(&first, &again)?,
        same_file(&first, &link)?
    );
    println!("{}", same_file(&first, &second)?);
    println!("{}", fs::metadata(&first)?.nlink());
    println!("{}", fs::symlink_metadata(&link)?.ino() == one.ino());
    for entry in fs::read_dir(&dir)? {
        let entry = entry?;
        if entry.file_name() == "again" {
            println!("{}", entry.ino() == one.ino());
        }
    }

    // what kind of thing it is
    for path in [first.as_path(), &dir, Path::new("/dev/null")] {
        let kind = fs::metadata(path)?.file_type();
        println!(
            "{} {} {} {} {} {}",
            kind.is_file(),
            kind.is_dir(),
            kind.is_fifo(),
            kind.is_socket(),
            kind.is_char_device(),
            kind.is_block_device()
        );
    }

    // is anyone there to read it?
    println!(
        "{} {}",
        io::stdout().is_terminal(),
        io::stdout().lock().is_terminal()
    );
    println!("{}", File::open(&first)?.is_terminal());
    fn colours<T: IsTerminal>(to: &T) -> &'static str {
        if to.is_terminal() {
            "colours"
        } else {
            "plain"
        }
    }
    println!("{}", colours(&io::stdout()));
    io::stdout().flush()?;
    fs::remove_dir_all(&dir)
}
