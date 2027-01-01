//! What the build script of another crate asks rustc with.

use std::env;
use std::ffi::OsString;
use std::io::Write;
use std::process::{Command, Stdio};

pub struct Rustc {
    program: OsString,
    out: OsString,
}

#[cfg(may_ask)]
impl Rustc {
    pub fn of_cargo() -> Rustc {
        Rustc {
            program: env::var_os("RUSTC").unwrap(),
            out: env::var_os("OUT_DIR").unwrap(),
        }
    }

    /// The 80 of `rustc 1.80.0 (..)`, by the one way to ask and by the other.
    pub fn minor(&self) -> Option<u32> {
        let short = Command::new(&self.program).arg("--version").output().ok()?;
        let long = Command::new(&self.program).arg("-vV").output().ok()?;
        let short = String::from_utf8(short.stdout).ok()?;
        let long = String::from_utf8(long.stdout).ok()?;
        let release = long
            .lines()
            .find_map(|line| line.strip_prefix("release: "))?;
        let host = long.lines().find_map(|line| line.strip_prefix("host: "))?;
        if !short.starts_with(&format!("rustc {release}")) || env::var("HOST").ok()? != host {
            return None;
        }
        release.split('.').nth(1)?.parse().ok()
    }

    fn asked(&self) -> Command {
        let mut command = Command::new(&self.program);
        command.args(["--crate-name=probe", "--crate-type=lib", "--emit=metadata"]);
        command.arg("--edition=2021").arg("--cap-lints=allow");
        command.arg("--out-dir").arg(&self.out);
        if let Some(target) = env::var_os("TARGET") {
            command.arg("--target").arg(target);
        }
        command.stderr(Stdio::null()).stdout(Stdio::null());
        command
    }

    pub fn takes_file(&self, file: &str) -> bool {
        self.asked()
            .arg(file)
            .status()
            .is_ok_and(|status| status.success())
    }

    pub fn takes(&self, text: &str) -> bool {
        let mut child = self.asked().arg("-").stdin(Stdio::piped()).spawn().unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(text.as_bytes())
            .unwrap();
        child.wait().unwrap().success()
    }
}
