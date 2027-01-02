//! What a Command has been told, asked of it again before it is started.

use std::ffi::OsStr;
use std::path::Path;
use std::process::Command;

fn said(order: &Command) -> String {
    let args: Vec<_> = order.get_args().map(|arg| arg.to_string_lossy()).collect();
    format!(
        "{} [{}]",
        order.get_program().to_string_lossy(),
        args.join(", ")
    )
}

fn main() {
    let mut order = Command::new("helm");
    println!("{} {:?}", said(&order), order.get_current_dir());
    order
        .arg("--steady")
        .args(["north", "by north west"])
        .current_dir("/tmp/bridge");
    println!("{} {:?}", said(&order), order.get_current_dir());
    println!(
        "{}",
        order.get_current_dir() == Some(Path::new("/tmp/bridge"))
    );
    let mut args = order.get_args();
    println!("{} {:?}", args.len(), args.size_hint());
    println!("{:?} then {} more", args.next(), args.len());
    println!("{}", order.get_args().any(|arg| arg == "north"));

    println!("{}", order.get_envs().count());
    order
        .env("WATCH", "first")
        .env("LAMP", "lit")
        .env_remove("FOG")
        .env("WATCH", "second");
    for (name, value) in order.get_envs() {
        println!("{:?} is {:?}", name, value);
    }
    println!("{}", order.get_envs().len());
    order.env_clear();
    println!("{:?}", order.get_envs().next());
    // there is nothing left to take a name out of
    order
        .env("SAIL", "set")
        .env("LAMP", "out")
        .env_remove("FOG")
        .env_remove("LAMP");
    let left: Vec<(&OsStr, Option<&OsStr>)> = order.get_envs().collect();
    println!("{:?}", left);
}
