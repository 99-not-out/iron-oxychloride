// fmt::from_fn: what a closure writes is a value that can be printed.

use std::fmt::{self, Display};

struct Crew(Vec<&'static str>);

impl fmt::Debug for Crew {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let names = fmt::from_fn(|f| f.debug_list().entries(&self.0).finish());
        let count = fmt::from_fn(|f| write!(f, "{} aboard", self.0.len()));
        f.debug_struct("Crew")
            .field("names", &names)
            .field("count", &count)
            .finish()
    }
}

fn joined<'a, T: Display>(items: &'a [T], between: &'a str) -> impl Display + 'a {
    fmt::from_fn(move |f| {
        for (i, item) in items.iter().enumerate() {
            if i > 0 {
                f.write_str(between)?;
            }
            item.fmt(f)?;
        }
        Ok(())
    })
}

fn main() {
    let crew = Crew(vec!["Ada", "Bo"]);
    println!("{crew:?}");
    println!("{crew:#?}");
    println!("{} {:>3}", joined(&[1, 2, 3], ", "), joined(&[4, 5], "|"));
    let padded = fmt::from_fn(|f| f.pad("mast"));
    println!(
        "[{padded:>7}] [{padded:<6}] [{padded:.2}] {}",
        padded.to_string().len()
    );
    println!(
        "{:?}",
        fmt::from_fn(|f| write!(f, "{:?} {}", f.width(), f.alternate()))
    );
}
