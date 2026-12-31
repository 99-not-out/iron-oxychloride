// A struct that keeps a closure, by a type parameter that is bound where the
// struct is declared, where a trait is implemented for it, or in both.
use std::fmt;
use std::io::{Read, Write};

struct Upto<F: Fn(u32) -> u32> {
    step: F,
    at: u32,
}

impl<F: Fn(u32) -> u32> Iterator for Upto<F> {
    type Item = u32;
    fn next(&mut self) -> Option<u32> {
        self.at = (self.step)(self.at);
        (self.at < 50).then_some(self.at)
    }
}

struct Again<F> {
    make: F,
    left: usize,
}

impl<T, F> Iterator for Again<F>
where
    F: FnMut() -> T,
{
    type Item = T;
    fn next(&mut self) -> Option<T> {
        self.left = self.left.checked_sub(1)?;
        Some((self.make)())
    }
}

struct AtTheEnd<F: FnMut()> {
    what: F,
}

impl<F: FnMut()> Drop for AtTheEnd<F> {
    fn drop(&mut self) {
        (self.what)();
    }
}

struct Loud<F>(F, Vec<u8>);

impl<F: Fn(u8) -> u8> Write for Loud<F> {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.1.extend(bytes.iter().map(|&b| (self.0)(b)));
        Ok(bytes.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

impl<F: Fn(u8) -> u8> Read for Loud<F> {
    fn read(&mut self, into: &mut [u8]) -> std::io::Result<usize> {
        let n = into.len().min(self.1.len());
        for (to, from) in into.iter_mut().zip(self.1.drain(..n)) {
            *to = from;
        }
        Ok(n)
    }
}

impl<F: Fn(u8) -> u8> fmt::Display for Loud<F> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{} loud bytes", self.1.len())
    }
}

fn boxed(by: u32) -> Box<dyn Fn() -> Box<dyn Iterator<Item = u32>>> {
    Box::new(move || {
        Box::new(
            Upto {
                step: move |n| n * 2 + by,
                at: 1,
            }
            .skip(1),
        )
    })
}

fn main() -> std::io::Result<()> {
    let plain: fn(u32) -> u32 = |n| n + 20;
    println!("{:?}", Upto { step: plain, at: 0 }.collect::<Vec<_>>());
    println!(
        "{:?} {}",
        boxed(3)().collect::<Vec<_>>(),
        boxed(1)().sum::<u32>()
    );
    let mut n = 0;
    let counted = Again {
        make: || {
            n += 1;
            format!("no. {n}")
        },
        left: 3,
    };
    println!("{:?}", counted.collect::<Vec<_>>());
    {
        let _last = AtTheEnd {
            what: || println!("the watch is over"),
        };
        println!("the watch begins");
    }
    let mut loud = Loud(|b: u8| b.to_ascii_uppercase(), vec![]);
    write!(loud, "ahoy {}", 7)?;
    println!("{loud}");
    let mut text = String::new();
    loud.read_to_string(&mut text)?;
    println!("{text} {loud}");
    Ok(())
}
