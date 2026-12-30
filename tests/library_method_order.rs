// Which method a call means, where the library has one of the name and a
// trait of the program's has another: what the type has itself comes first,
// then what a trait gives the type, and only then what the type dereferences
// to has. So a trait's method for a `Vec` is found before a slice's own.

trait Docked {
    fn starts_with(&self, start: &[u32]) -> bool;
    fn is_sorted(&self) -> bool;
    fn partition_point(&self, mark: u32) -> String;
}

impl Docked for Vec<u32> {
    fn starts_with(&self, start: &[u32]) -> bool {
        println!("  the trait's, for a Vec of {}", self.len());
        start.is_empty()
    }
    fn is_sorted(&self) -> bool {
        println!("  the trait's, for a Vec");
        false
    }
    fn partition_point(&self, mark: u32) -> String {
        format!("the trait's, at {mark}")
    }
}

trait Listed {
    fn ends_with(&self, end: &[u32]) -> &'static str;
}

// (a slice has `ends_with` itself: that is found for a slice, and for a Vec
// before this, which is a trait's for what the Vec dereferences to)
impl Listed for [u32] {
    fn ends_with(&self, _end: &[u32]) -> &'static str {
        "the trait's, for a slice"
    }
}

trait Weighed {
    fn take_if(&mut self, kilos: u32) -> u32;
    fn is_none_or(self, kilos: u32) -> u32;
}

// (and an Option has these itself: the trait's are never found by a call
// with a dot)
impl Weighed for Option<u32> {
    fn take_if(&mut self, kilos: u32) -> u32 {
        kilos + 1
    }
    fn is_none_or(self, kilos: u32) -> u32 {
        kilos + 2
    }
}

fn main() {
    let row = vec![3u32, 5, 8];
    println!("{}", row.starts_with(&[3, 5]));
    println!("{}", row.is_sorted());
    println!("{}", row.partition_point(5));
    // by the slice, the library's
    println!("{} {}", row[..].starts_with(&[3, 5]), row.as_slice().is_sorted());
    println!("{}", row[..].partition_point(|&n| n < 5));
    let fixed = [3u32, 5, 8];
    println!("{} {}", fixed.starts_with(&[3, 5]), fixed.is_sorted());
    // the slice's own, whatever a trait gives a slice
    println!("{} {}", row.ends_with(&[8]), fixed.ends_with(&[5]));
    println!("{}", Listed::ends_with(&row[..], &[8]));
    let mut held = Some(40u32);
    println!("{:?} {:?}", held.take_if(|kilos| *kilos > 30), held);
    println!("{}", Some(1u32).is_none_or(|kilos| kilos > 30));
    println!("{} {}", Weighed::take_if(&mut held, 7), Weighed::is_none_or(held, 7));
}
