// A file by the number that the system has for it: lent, copied, given away
// and made a file again.

use std::fs::{self, File};
use std::io::{self, Read, Seek, SeekFrom, Write};
use std::os::fd::{AsFd, BorrowedFd, OwnedFd};
use std::os::unix::io::{AsRawFd, FromRawFd, IntoRawFd, RawFd};
use std::process::{Command, Stdio};
use std::rc::Rc;

fn size_of(lent: BorrowedFd<'_>) -> io::Result<u64> {
    Ok(File::from(lent.try_clone_to_owned()?).metadata()?.len())
}

fn size_of_any<F: AsFd>(open: F) -> io::Result<u64> {
    size_of(open.as_fd())
}

fn number<T: AsRawFd>(of: &T) -> RawFd {
    of.as_raw_fd()
}

struct Held {
    file: Option<File>,
}

impl AsRawFd for Held {
    fn as_raw_fd(&self) -> RawFd {
        self.file.as_ref().unwrap().as_raw_fd()
    }
}

fn main() -> io::Result<()> {
    let path = std::env::temp_dir().join(format!("numbers-{}", std::process::id()));
    fs::write(&path, "one two three")?;

    println!(
        "{} {} {}",
        number(&io::stdin()),
        number(&io::stdout()),
        number(&io::stderr())
    );
    println!("{}", io::stdout().as_fd().as_raw_fd());

    let file = File::open(&path)?;
    println!(
        "{} {}",
        number(&file) > 2,
        number(&file) == file.as_fd().as_raw_fd()
    );
    println!("{}", size_of(file.as_fd())?);

    // a copy has a number of its own, and the place in the file is shared
    let mut copy = file.try_clone()?;
    println!("{}", copy.as_raw_fd() != file.as_raw_fd());
    let mut start = [0u8; 4];
    copy.read_exact(&mut start)?;
    let mut rest = String::new();
    (&file).read_to_string(&mut rest)?;
    println!("{:?} {rest:?}", std::str::from_utf8(&start).unwrap());

    // given away, and a file again
    let given = file.into_raw_fd();
    let mut again = unsafe { File::from_raw_fd(given) };
    again.seek(SeekFrom::Start(8))?;
    let mut end = String::new();
    again.read_to_string(&mut end)?;
    println!("{end}");

    let owned: OwnedFd = again.into();
    let mut third = File::from(owned);
    third.rewind()?;
    println!("{}", io::read_to_string(&mut third)?.len());

    // what leads to a file has its number, and so has an end of a pipe
    let shared = Rc::new(File::open(&path)?);
    println!("{}", number(&shared) == number(&*shared));
    println!("{} {}", size_of_any(&shared)?, size_of_any(&*shared)?);
    println!("{}", size_of_any(Box::new(File::open(&path)?))?);
    let mut child = Command::new("cat")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    let end = child.stdin.take().unwrap();
    println!(
        "{}",
        end.as_raw_fd() != child.stdout.as_ref().unwrap().as_raw_fd()
    );
    let mut end = unsafe { File::from_raw_fd(end.into_raw_fd()) };
    end.write_all(b"through a pipe")?;
    drop(end);
    let mut whole = File::from(OwnedFd::from(child.stdout.take().unwrap()));
    println!("{:?}", io::read_to_string(&mut whole)?);
    println!("{}", child.wait()?.success());

    let held = Held { file: Some(third) };
    println!("{}", held.as_raw_fd() == number(&held));

    let mut out = File::options().append(true).open(&path)?;
    let copy = out.as_fd().try_clone_to_owned()?;
    out.write_all(b"!")?;
    File::from(copy).write_all(b"?")?;
    drop(out);
    println!("{}", fs::read_to_string(&path)?);
    fs::remove_file(&path)
}
