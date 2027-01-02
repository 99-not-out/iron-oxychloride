//! The number of a device is unsigned, whatever the system keeps it as: that
//! of /dev is below nought on macOS.

use std::fs;
use std::io;
use std::os::unix::fs::{FileTypeExt, MetadataExt};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct Place {
    device: u64,
    number: u64,
}

fn place(path: &str) -> io::Result<Place> {
    let about = fs::metadata(path)?;
    Ok(Place {
        device: about.dev(),
        number: about.ino(),
    })
}

fn main() -> io::Result<()> {
    let (null, zero) = (place("/dev/null")?, place("/dev/zero")?);
    println!("{} {}", null.device == zero.device, null == zero);
    println!("{}", null == place("/dev/../dev/null")?);
    println!(
        "{}",
        null.device.leading_zeros() + null.device.leading_ones() > 0
    );
    println!("{}", format!("{:x}", null.device).len() <= 16);

    let about = fs::metadata("/dev/null")?;
    println!("{}", about.file_type().is_char_device());
    println!("{}", about.rdev() == fs::metadata("/dev/null")?.rdev());
    println!("{}", about.rdev() != fs::metadata("/dev/zero")?.rdev());
    Ok(())
}
