// A trait of the program's that is implemented for `String` itself gives it
// a method before the `str` that a String leads to is asked: whatever the
// `str` has by that name. What String has of its own comes before both.

trait Tidy {
    fn trim(&self) -> String;
    fn len(&self) -> usize;
    fn lines(&self) -> Vec<String>;
    fn contains(&self, other: u32) -> bool;
    fn to_uppercase(self) -> String;
}

impl Tidy for String {
    fn trim(&self) -> String {
        format!("<{}>", self.as_str().trim())
    }
    fn len(&self) -> usize {
        1000
    }
    fn lines(&self) -> Vec<String> {
        self.split('/').map(String::from).collect()
    }
    fn contains(&self, other: u32) -> bool {
        self.as_str().contains(&other.to_string())
    }
    fn to_uppercase(self) -> String {
        format!("{}!", self)
    }
}

// and one that is implemented for `str`, which has its own first
trait Louder {
    fn trim(&self) -> u8;
    fn louder(&self) -> String;
}

impl Louder for str {
    fn trim(&self) -> u8 {
        7
    }
    fn louder(&self) -> String {
        self.to_uppercase()
    }
}

struct Label {
    text: String,
}

fn main() {
    let path = String::from("  marsh/7/reed ");
    println!("{:?}", path.trim());
    println!("{:?}", Tidy::trim(&path));
    println!("{:?}", <str>::trim(&path));
    println!("{:?}", Louder::trim("  marsh"));
    println!("{:?}", "  marsh".trim());
    // String has a `len` of its own
    println!("{} {}", path.len(), Tidy::len(&path));
    println!("{:?}", path.lines());
    println!("{:?}", path.as_str().lines().collect::<Vec<_>>());
    println!("{} {}", path.contains(7), path.contains(8));
    println!("{}", path.as_str().contains('m'));

    // through a reference, a Box and a field
    let lent = &path;
    println!("{:?} {:?}", lent.trim(), lent.contains(7));
    let boxed = Box::new(String::from(" fen "));
    println!("{:?}", boxed.trim());
    let label = Label { text: String::from(" bog ") };
    println!("{:?} {:?}", label.text.trim(), label.text.louder());

    // what only `str` has is found through the String
    println!("{:?} {:?}", path.find("reed"), path.starts_with("  marsh"));
    println!("{:?}", path.to_uppercase());
}
