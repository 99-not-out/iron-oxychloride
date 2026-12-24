// How a File shows itself with {:?}: its descriptor, where it is, and what it
// was opened for. The descriptor's number and the directory are whatever they
// happen to be, so neither is printed here.

use std::fs::{self, File, OpenOptions};
use std::io::{self, BufReader, BufWriter, Cursor};

fn shown(file: &File, here: &str) -> String {
    let text = format!("{:?}", file);
    let (head, rest) = text.split_once(", ").unwrap();
    let number = head.strip_prefix("File { fd: ").unwrap();
    assert!(number.parse::<u32>().is_ok(), "no descriptor in {:?}", head);
    rest.replace(here, "<here>")
}

fn main() -> io::Result<()> {
    let here = fs::canonicalize(".")?;
    let here = here.to_str().unwrap();
    let made = File::create("shown.txt")?;
    println!("{}", shown(&made, here));
    let read = File::open("shown.txt")?;
    println!("{}", shown(&read, here));
    let both = OpenOptions::new().read(true).write(true).open("shown.txt")?;
    println!("{}", shown(&both, here));
    let added = OpenOptions::new().append(true).open("shown.txt")?;
    println!("{}", shown(&added, here));
    let fresh = File::create_new("newer.txt")?;
    println!("{}", shown(&fresh, here));

    // spread over lines
    for line in format!("{:#?}", read).lines() {
        if !line.contains("fd:") {
            println!("{}", line.replace(here, "<here>"));
        }
    }

    // and inside something else
    let held = Some(&both);
    println!("{}", format!("{:?}", held).ends_with("read: true, write: true })"));

    // the options a File is opened with
    println!("{:?}", OpenOptions::new().read(true).append(true));
    println!("{:?}", File::options().write(true).create(true).truncate(true));
    println!("{:?}", OpenOptions::new().create_new(true));

    // what is known about a file: Rust goes on to its permissions and its
    // times, which are not the same twice
    let about = format!("{:?}", fs::metadata("shown.txt")?);
    println!("{}", about.starts_with("Metadata { file_type: FileType { is_file: true, is_dir: false, is_symlink: false, .. }, "));
    println!("{} {}", about.contains(", len: 0, "), about.ends_with(", .. }"));
    println!("{:?}", fs::metadata(".")?.file_type());
    println!("{:#?}", fs::metadata("shown.txt")?.file_type());

    // the standard streams, and what is wrapped around a reader or a writer
    println!("{:?} {:?} {:?}", io::stdin(), io::stdout(), io::stderr());
    println!("{:?} {:?} {:?}", io::stdin().lock(), io::stdout().lock(), io::stderr().lock());
    println!("{:?}", BufWriter::new(Vec::<u8>::new()));
    println!("{:?}", BufReader::new(&b"abc"[..]));
    println!("{:?}", BufReader::new(Cursor::new(vec![1u8, 2])));
    Ok(())
}
