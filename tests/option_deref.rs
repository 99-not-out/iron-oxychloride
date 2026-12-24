// Option::as_deref and as_deref_mut: from an `Option<String>` to an `Option<&str>`, from
// an `Option<Box<T>>` to an `Option<&T>`, without taking what the Option holds.
struct Link {
    name: String,
    next: Option<Box<Link>>,
}

struct Chain {
    head: Option<Box<Link>>,
}

impl Chain {
    fn new() -> Chain {
        Chain { head: None }
    }

    fn push(&mut self, name: &str) {
        let next = self.head.take();
        self.head = Some(Box::new(Link { name: name.to_string(), next }));
    }

    fn first(&self) -> Option<&Link> {
        self.head.as_deref()
    }

    fn first_mut(&mut self) -> Option<&mut Link> {
        self.head.as_deref_mut()
    }

    fn names(&self) -> Vec<&str> {
        let mut names = Vec::new();
        let mut at = self.head.as_deref();
        while let Some(link) = at {
            names.push(link.name.as_str());
            at = link.next.as_deref();
        }
        names
    }

    fn walk(&self) -> Walk<'_> {
        Walk { at: self.head.as_deref() }
    }
}

struct Walk<'a> {
    at: Option<&'a Link>,
}

impl<'a> Iterator for Walk<'a> {
    type Item = &'a str;

    fn next(&mut self) -> Option<&'a str> {
        self.at.map(|link| {
            self.at = link.next.as_deref();
            link.name.as_str()
        })
    }
}

fn greeting(title: Option<&str>) -> String {
    match title {
        Some(title) => format!("Good day, {}", title),
        None => String::from("Good day"),
    }
}

fn total(weights: Option<&[u32]>) -> u32 {
    weights.map_or(0, |w| w.iter().sum())
}

fn main() {
    // an Option<String> seen as an Option<&str>
    let title: Option<String> = Some(String::from("captain"));
    let nobody: Option<String> = None;
    println!("{} / {}", greeting(title.as_deref()), greeting(nobody.as_deref()));
    println!("{:?} {:?}", title.as_deref(), nobody.as_deref());
    println!("{}", title.as_deref().unwrap_or("stranger"));
    println!("{}", nobody.as_deref().unwrap_or("stranger"));
    println!("{}", title.as_deref() == Some("captain"));
    match title.as_deref() {
        Some("captain") => println!("aye aye"),
        Some(other) => println!("who is {}?", other),
        None => println!("silence"),
    }
    println!("{:?}", title);

    // an Option<Vec<T>> seen as an Option<&[T]>
    let cargo = Some(vec![3, 4, 5]);
    println!("{} {}", total(cargo.as_deref()), total(None));
    println!("{:?}", cargo.as_deref().map(|w| w.len()));
    if let Some([first, rest @ ..]) = cargo.as_deref() {
        println!("{} then {:?}", first, rest);
    }

    // an Option<Box<T>> seen as an Option<&T>: walking a chain of boxes
    let mut chain = Chain::new();
    println!("{:?}", chain.first().map(|link| link.name.len()));
    for name in ["shackle", "swivel", "ring"] {
        chain.push(name);
    }
    println!("{:?}", chain.names());
    println!("{:?}", chain.first().map(|link| &link.name));
    println!("{}", chain.walk().collect::<Vec<_>>().join(" > "));

    // as_deref_mut: the same, to change what is there
    if let Some(link) = chain.first_mut() {
        link.name.push_str(" (new)");
    }
    let mut note = Some(String::from("low tide"));
    if let Some(text) = note.as_deref_mut() {
        text.make_ascii_uppercase();
    }
    let mut hail = String::from("AHOY, Ünder");
    hail.make_ascii_lowercase();
    println!("{}", hail);
    let mut soundings = Some(vec![9, 2, 7]);
    if let Some(depths) = soundings.as_deref_mut() {
        depths.sort();
        depths[0] = 0;
    }
    let mut count: Option<Box<u32>> = Some(Box::new(1));
    if let Some(n) = count.as_deref_mut() {
        *n += 41;
    }
    let mut missing: Option<Box<u32>> = None;
    println!("{:?} {:?} {:?} {:?} {:?}", chain.names(), note, soundings, count, missing.as_deref_mut());

    // a Result does the same for what it holds when it is Ok
    let berth: Result<String, String> = Ok(String::from("quay nine"));
    let refused: Result<Vec<u8>, String> = Err(String::from("harbour full"));
    println!("{:?} {:?}", berth.as_deref(), refused.as_deref());
    println!("{}", berth.as_deref().map(|b| b.len()).unwrap_or(0) + refused.as_deref().map_or(100, |r| r.len()));
}
