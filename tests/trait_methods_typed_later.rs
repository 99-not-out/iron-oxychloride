// A method by its trait's path, `Put::put(&item, ..)`, where nothing has said yet
// what the item is: in a closure, that is what it is called with further on.

trait Put {
    fn put(&self, to: &mut String);
    fn twice(&self) -> String {
        let mut text = String::new();
        self.put(&mut text);
        self.put(&mut text);
        text
    }
    fn used(self) -> usize;
}

impl<T: Put + Clone> Put for &T {
    fn put(&self, to: &mut String) {
        to.push('&');
        (**self).put(to)
    }
    fn used(self) -> usize {
        self.clone().used() + 100
    }
}

impl Put for String {
    fn put(&self, to: &mut String) {
        to.push_str(self)
    }
    fn used(self) -> usize {
        self.len()
    }
}

impl Put for u8 {
    fn put(&self, to: &mut String) {
        *to += &format!("#{self}")
    }
    fn used(self) -> usize {
        self as usize
    }
}

trait Wind {
    fn wind(&mut self, turns: u8) -> usize;
}

impl Wind for u8 {
    fn wind(&mut self, turns: u8) -> usize {
        *self += turns;
        *self as usize
    }
}

impl Wind for String {
    fn wind(&mut self, turns: u8) -> usize {
        (0..turns).for_each(|_| self.push('~'));
        self.len()
    }
}

fn joined<T: Put>(items: Vec<T>) -> String {
    let mut text = String::new();
    let mut add = |item| Put::put(&item, &mut text);
    for item in items {
        add(item);
    }
    text
}

fn wrapped(deep: bool) -> (Option<String>, Option<String>) {
    if deep {
        let wrap = |inside| {
            let mut text = String::from("<");
            Put::put(&inside, &mut text);
            text.push('>');
            text
        };
        (
            Some(wrap("a".to_string())),
            Some(wrap(wrap("b".to_string()))),
        )
    } else {
        (None, None)
    }
}

fn main() {
    println!("{:?} {:?}", wrapped(true), wrapped(false));
    println!(
        "{} {}",
        joined(vec![1u8, 2]),
        joined(vec!["x".to_string(), "y".to_string()])
    );

    let twice = |item| Put::twice(&item);
    println!("{}", twice(7u8));
    let lent = |item| Put::twice(&item);
    println!("{}", lent(&String::from("z")));

    // kept as a value, and told of its type by the call
    let used = Put::used;
    println!("{}", used(String::from("four")));
    let used = Put::used;
    println!("{}", used(&4u8));

    let mut tightened = |mut spring| {
        Wind::wind(&mut spring, 2);
        Wind::wind(&mut spring, 3);
        spring
    };
    println!("{}", tightened(String::from("s")));

    let item = Default::default();
    let text = Put::twice(&item);
    let item: u8 = item;
    println!("{text} {item}");
}
