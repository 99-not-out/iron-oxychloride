// What a program is started with and what it leaves with; and readers and
// writers that have nothing behind them.
use std::env;
use std::ffi::OsString;
use std::io::{self, BufRead, Read, Write};
use std::process::ExitCode;

fn pick(quiet: bool) -> Box<dyn Write> {
    if quiet {
        Box::new(io::sink())
    } else {
        Box::new(io::stdout())
    }
}

fn source(any: bool) -> Box<dyn BufRead> {
    if any {
        Box::new(io::Cursor::new("one\ntwo\n"))
    } else {
        Box::new(io::empty())
    }
}

fn copied<W: Write>(mut out: W) -> io::Result<W> {
    for line in source(true).lines() {
        writeln!(out, "> {}", line?)?;
    }
    out.flush()?;
    Ok(out)
}

fn check(wanted: usize) -> Result<ExitCode, String> {
    match wanted {
        0 => Ok(ExitCode::SUCCESS),
        1 => Ok(ExitCode::FAILURE),
        n => Err(format!("{n} is no outcome")),
    }
}

fn main() -> ExitCode {
    for quiet in [true, false] {
        writeln!(pick(quiet), "quiet: {quiet}").unwrap();
        copied(pick(quiet)).unwrap();
    }
    let mut sink = copied(io::sink()).unwrap();
    println!("{:?}", sink.write(b"four").unwrap());

    let mut all = String::new();
    println!(
        "{} {all:?}",
        source(false).read_to_string(&mut all).unwrap()
    );
    println!("{}", source(false).lines().count());
    println!("{:?}", io::copy(&mut source(true), &mut sink).unwrap());

    println!("{:?}", env::var_os("CLRUST_IS_NOT_SET"));
    unsafe { env::set_var("CLRUST_IS_SET", "to this") };
    let there: Option<OsString> = env::var_os("CLRUST_IS_SET");
    println!("{there:?}");
    let ours: Vec<(String, String)> = env::vars()
        .filter(|(name, _)| name.starts_with("CLRUST_IS"))
        .collect();
    println!("{ours:?}");
    println!("{}", env::args_os().len() == env::args().count());
    println!("{}", env::current_exe().unwrap().is_absolute());
    println!(
        "{}",
        ["macos", "linux", "windows"].contains(&env::consts::OS)
    );
    println!("{}", env::consts::ARCH.is_empty());

    println!("{:?} {:?}", check(0).is_ok(), check(2));
    match check(1) {
        Ok(_) => ExitCode::from(3),
        Err(_) => ExitCode::SUCCESS,
    }
}
