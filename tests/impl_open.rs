// A parameter that is an `impl Trait` of a trait with an associated type, and
// that does not say what that type is: a type parameter without a name.

use std::fmt::{Debug, Display};
use std::net::{SocketAddr, ToSocketAddrs};
use std::ops::Mul;

trait Hold {
    type Cargo: Debug;
    fn unload(&self) -> Vec<Self::Cargo>;
    fn name(&self) -> String {
        String::from("hold")
    }
}

struct Grain(u32);
struct Mail(&'static str);

impl Hold for Grain {
    type Cargo = u32;
    fn unload(&self) -> Vec<u32> {
        (0..self.0).collect()
    }
}

impl Hold for Mail {
    type Cargo = String;
    fn unload(&self) -> Vec<String> {
        self.0.split(' ').map(String::from).collect()
    }
    fn name(&self) -> String {
        format!("mail of {}", self.0.len())
    }
}

fn count(hold: impl Hold) -> usize {
    hold.unload().len()
}

fn seen(hold: &impl Hold) -> String {
    format!("{}: {:?}", hold.name(), hold.unload())
}

fn passed_on(hold: impl Hold, label: impl Display) -> String {
    format!("{label} {}", counted(&hold) + count(hold))
}

fn counted<H: Hold>(hold: &H) -> usize {
    hold.unload().len() * 100
}

// two of them are two types
fn both(first: impl Hold, second: impl Hold) -> String {
    format!("{:?} {:?}", first.unload().pop(), second.unload().pop())
}

fn beside<T: Debug>(mark: T, hold: impl Hold + Clone) -> String {
    let again = hold.clone();
    format!("{mark:?} {} {}", hold.unload().len(), again.name())
}

#[derive(Clone)]
struct Empty;

impl Hold for Empty {
    type Cargo = ();
    fn unload(&self) -> Vec<()> {
        Vec::new()
    }
}

struct Dock {
    at: Vec<SocketAddr>,
}

impl Dock {
    fn new(at: impl ToSocketAddrs) -> std::io::Result<Dock> {
        Ok(Dock {
            at: at.to_socket_addrs()?.collect(),
        })
    }

    fn also(mut self, at: impl ToSocketAddrs) -> Self {
        self.at.extend(at.to_socket_addrs().unwrap());
        self
    }
}

trait Crane {
    fn lift(&self, hold: impl Hold) -> String;
    fn lift_twice(&self, hold: &impl Hold) -> String {
        format!("{:?}{:?}", hold.unload(), hold.unload())
    }
}

impl Crane for Dock {
    fn lift(&self, hold: impl Hold) -> String {
        format!("{} lifts {:?}", self.at.len(), hold.unload())
    }
}

mod yard {
    pub fn stacked(hold: impl super::Hold) -> usize {
        hold.unload().len() + 1
    }

    pub fn all_of(holds: &[impl super::Hold]) -> usize {
        holds.iter().map(|hold| hold.unload().len()).sum()
    }
}

fn doubled(n: impl Mul<Output = i32> + Copy) -> i32 {
    n * n
}

fn main() -> std::io::Result<()> {
    println!("{} {}", count(Grain(4)), count(Mail("to the north")));
    println!("{} / {}", seen(&Grain(2)), seen(&Mail("a b")));
    println!(
        "{} {}",
        passed_on(Grain(3), "grain"),
        passed_on(Mail("x"), 7)
    );
    println!("{}", both(Grain(3), Mail("last word")));
    println!("{}", both(Mail("one"), Empty));
    println!("{}", beside('m', Empty));
    let dock = Dock::new("127.0.0.1:80")?.also(("127.0.0.1", 81));
    println!("{:?}", dock.at);
    println!("{}", dock.lift(Mail("two bags")));
    println!("{}", dock.lift_twice(&Grain(2)));
    println!("{} {}", yard::stacked(Grain(1)), doubled(12));
    println!("{}", yard::all_of(&[Grain(1), Grain(5)]));
    println!("{}", Dock::new("no port").map(|d| d.at.len()).unwrap_err());
    Ok(())
}
