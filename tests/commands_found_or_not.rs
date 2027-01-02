//! Where the program of a `Command` is looked for, what can be run, what is
//! said of what cannot, and whom what was started belongs to.

use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

fn told(command: &mut Command) -> String {
    match command.output() {
        Ok(out) => format!(
            "{} {:?} {:?}",
            out.status,
            String::from_utf8_lossy(&out.stdout),
            String::from_utf8_lossy(&out.stderr)
        ),
        Err(e) => format!("{:?}, {:?}: {e}", e.kind(), e.raw_os_error()),
    }
}

/// A file that may be run.
fn script(at: PathBuf, text: &str) -> io::Result<()> {
    fs::write(&at, text)?;
    let marked = Command::new("chmod").arg("755").arg(&at).status()?;
    assert!(marked.success() && fs::metadata(&at)?.mode() & 0o111 != 0);
    Ok(())
}

fn fill(yard: &Path) -> io::Result<()> {
    fs::create_dir_all(yard.join("sheds"))?;
    script(yard.join("sheds/horn"), "#!/bin/sh\necho toot $1 $SEA\n")?;
    script(yard.join("sheds/true"), "#!/bin/sh\necho one of ours\n")?;
    script(yard.join("sheds/bell"), "echo ding $1\n")?;
    script(yard.join("sheds/lost"), "#!/no/such/shell\n")?;
    fs::write(yard.join("sheds/list"), "echo not to be run\n")
}

fn main() -> io::Result<()> {
    let yard = std::env::temp_dir().join(format!("clrust-yard-{}", std::process::id()));
    fill(&yard)?;
    let sheds = yard.join("sheds");

    println!("-- by where it is");
    println!("{}", told(Command::new(sheds.join("horn")).arg("a")));
    println!("{}", told(Command::new(sheds.join("bell")).arg("b")));
    println!("{}", told(&mut Command::new(sheds.join("lost"))));
    println!("{}", told(&mut Command::new(sheds.join("list"))));
    println!("{}", told(&mut Command::new(&sheds)));
    println!("{}", told(&mut Command::new(sheds.join("none"))));

    println!("-- from another directory");
    println!("{}", told(Command::new("ls").current_dir(&sheds)));
    println!(
        "{}",
        told(Command::new("./sheds/horn").arg("c").current_dir(&yard))
    );
    println!(
        "{}",
        told(Command::new("./bell").arg("d").current_dir(&sheds))
    );
    println!("{}", told(Command::new("./none").current_dir(&sheds)));
    println!(
        "{}",
        told(Command::new("ls").current_dir(yard.join("nowhere")))
    );

    println!("-- along a path");
    println!("{}", told(&mut Command::new("no-such-program-of-ours")));
    println!("{}", told(Command::new("[").args(["3", "-gt", "2", "]"])));
    println!(
        "{}",
        told(
            Command::new("horn")
                .arg("e")
                .env("PATH", &sheds)
                .env("SEA", "calm")
        )
    );
    println!(
        "{}",
        told(Command::new("bell").arg("f").env("PATH", &sheds))
    );
    println!("{}", told(Command::new("true").env("PATH", &sheds)));
    println!("{}", told(Command::new("list").env("PATH", &sheds)));
    println!("{}", told(Command::new("ls").env("PATH", "/nowhere")));
    println!("{}", told(Command::new("true").env_remove("PATH")));
    println!(
        "{}",
        told(Command::new("env").env_clear().env("SEA", "rough"))
    );
    println!("{}", told(Command::new("env").env_clear()));

    // What shares the terminal has to be of the group that the terminal is for:
    // another that reads from it is stopped, and never ends.
    println!("-- with our standard input");
    let asks = "test $(ps -o pgid= -p $$) = $(ps -o pgid= -p $PPID) && echo of our group";
    let out = Command::new("sh")
        .args(["-c", asks])
        .stdin(Stdio::inherit())
        .output()?;
    print!("{}", String::from_utf8_lossy(&out.stdout));

    fs::remove_dir_all(&yard)
}
