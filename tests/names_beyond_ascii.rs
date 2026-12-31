// Files, directories, links and variables whose names are not in ASCII, and
// what the system says of each when it will not do what is asked.

use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::Path;

fn said<T>(what: &str, answer: io::Result<T>) {
    match answer {
        Ok(_) => println!("{what}: done"),
        Err(e) => println!(
            "{what}: {:?} {:?} {e}",
            e.kind(),
            e.raw_os_error().is_some()
        ),
    }
}

fn names(dir: &Path) -> io::Result<Vec<String>> {
    let mut found = Vec::new();
    for entry in fs::read_dir(dir)? {
        found.push(entry?.file_name().into_string().unwrap());
    }
    found.sort();
    Ok(found)
}

fn main() -> io::Result<()> {
    let home = std::env::temp_dir().join(format!("clrust-ñandú-{}", std::process::id()));
    fs::create_dir(&home)?;
    let log = home.join("журнал.txt");
    fs::write(&log, "première marée\n")?;

    said("link", fs::hard_link(&log, home.join("リンク")));
    said("link again", fs::hard_link(&log, home.join("リンク")));
    said(
        "link to nothing",
        fs::hard_link(home.join("niño"), home.join("x")),
    );
    #[cfg(unix)]
    {
        said(
            "symlink",
            std::os::unix::fs::symlink("журнал.txt", home.join("→")),
        );
        said(
            "symlink again",
            std::os::unix::fs::symlink("журнал.txt", home.join("→")),
        );
        println!("{:?}", fs::read_link(home.join("→"))?);
    }
    println!("{}", fs::read_to_string(home.join("→"))?.trim_end());
    fs::create_dir(home.join("🚢"))?;
    println!("{:?} {:?}", names(&home)?, names(&home.join("🚢"))?);
    said("list a file", fs::read_dir(&log));
    said("list nothing", fs::read_dir(home.join("rien-là")));

    let mut file = File::options().append(true).open(&log)?;
    said("cut", file.set_len(8));
    file.write_all("é!".as_bytes())?;
    said("to the disk", file.sync_all());
    let mut file = File::open(&log)?;
    let mut text = String::new();
    said("read", file.read_to_string(&mut text));
    println!("{text:?}");
    said("cut what is only read", File::open(&log)?.set_len(1));
    println!("{}", fs::copy(&log, home.join("ôter"))?);

    std::env::set_current_dir(home.join("🚢"))?;
    println!("{:?}", std::env::current_dir()?.file_name());
    println!("{}", Path::new("../журнал.txt").exists());
    said("into a file", std::env::set_current_dir("../журнал.txt"));
    said("into nothing", std::env::set_current_dir("là"));
    std::env::set_current_dir("..")?;

    std::env::set_var("CLRUST_ÉTÉ", "35 °C");
    println!("{:?}", std::env::var("CLRUST_ÉTÉ"));
    std::env::remove_var("CLRUST_ÉTÉ");
    println!("{:?}", std::env::var("CLRUST_ÉTÉ"));

    said("remove what is not empty", fs::remove_dir(&home));
    said("remove a file as a directory", fs::remove_dir(&log));
    said("remove", fs::remove_dir(home.join("🚢")));
    said("remove again", fs::remove_dir(home.join("🚢")));
    std::env::set_current_dir(std::env::temp_dir())?;
    fs::remove_dir_all(&home)?;
    println!("{}", home.exists());
    Ok(())
}
