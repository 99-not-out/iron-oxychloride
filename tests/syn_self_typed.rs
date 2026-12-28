// What a method is called on may be written with its type: `self: Self` is
// `self`, `self: &Self` is `&self` and `self: &mut Self` is `&mut self`, with
// a lifetime or without, in an impl or in a trait. And `Self` may be written
// out there, as the impl has it.

struct Crate {
    label: String,
    weight: u32,
}

impl Crate {
    fn peek(self: &Self) -> u32 {
        self.weight
    }

    fn grow(self: &mut Self, by: u32) {
        self.weight += by;
    }

    fn unpack(self: Self) -> u32 {
        self.weight * 2
    }

    fn tare(mut self: Self, pallet: u32) -> Self {
        self.weight -= pallet;
        self
    }

    // what is lent comes from `self`, by the lifetime that is written or by
    // the one that is not
    fn label(self: &Self) -> &str {
        &self.label
    }

    fn marked<'a>(self: &'a Self, _other: &str) -> &'a str {
        &self.label[..1]
    }

    fn relabel<'a>(self: &'a mut Self, label: &str) -> &'a mut String {
        self.label = label.to_string();
        &mut self.label
    }

    // `Self`, written out
    fn heavier(self: &Crate, other: &Crate) -> bool {
        self.weight > other.weight
    }

    fn merge(mut self: Crate, other: Crate) -> Crate {
        self.weight += other.weight;
        self
    }
}

struct Hold<T> {
    cargo: Vec<T>,
}

impl<T: Copy> Hold<T> {
    fn count(self: &Self) -> usize {
        self.cargo.len()
    }

    fn stow(self: &mut Self, item: T) -> &mut Self {
        self.cargo.push(item);
        self
    }

    fn first(self: &Hold<T>) -> T {
        self.cargo[0]
    }

    fn empty(self: Self) -> Vec<T> {
        self.cargo
    }
}

// In a trait, and in the impls of it: either may write it the short way.
trait Stowed {
    fn tons(self: &Self) -> u32;
    fn lighten(self: &mut Self);
    fn scrap(self: Self) -> String;

    fn overweight(self: &Self) -> bool {
        self.tons() > 10
    }
}

impl Stowed for Crate {
    fn tons(&self) -> u32 {
        self.weight
    }

    fn lighten(self: &mut Self) {
        self.weight /= 2;
    }

    fn scrap(self) -> String {
        format!("{} is scrapped", self.label)
    }
}

struct Barrel(u32);

impl Stowed for Barrel {
    fn tons(self: &Barrel) -> u32 {
        self.0
    }

    fn lighten(&mut self) {
        self.0 -= 1;
    }

    fn scrap(self: Self) -> String {
        format!("a barrel of {} is scrapped", self.0)
    }
}

// A macro may be handed the type.
macro_rules! reader {
    ($name:ident, $receiver:ty, $field:tt) => {
        fn $name(self: $receiver) -> u32 {
            self.$field
        }
    };
}

impl Barrel {
    reader!(staves, &Self, 0);
    reader!(spent, Self, 0);
}

fn main() {
    let mut tea = Crate { label: String::from("tea"), weight: 4 };
    tea.grow(3);
    println!("{} {} {}", tea.peek(), Crate::peek(&tea), tea.label());
    println!("{}", tea.marked("unread"));
    tea.relabel("green tea").push_str(", loose");
    println!("{}", tea.label());

    let salt = Crate { label: String::from("salt"), weight: 20 };
    println!("{} {}", tea.heavier(&salt), salt.heavier(&tea));
    println!("{} {}", tea.overweight(), salt.overweight());

    let mut on_deck: Vec<Box<dyn Stowed>> = vec![
        Box::new(Crate { label: String::from("nails"), weight: 30 }),
        Box::new(Barrel(12)),
    ];
    for item in on_deck.iter_mut() {
        item.lighten();
    }
    for item in on_deck.iter() {
        println!("{} {}", item.tons(), item.overweight());
    }

    let both = tea.merge(salt).tare(2);
    println!("{} {}", both.label, both.peek());
    println!("{}", both.unpack());
    println!("{}", Barrel(3).scrap());
    println!("{}", Crate { label: String::from("an old crate"), weight: 1 }.scrap());
    println!("{} {}", Barrel(9).staves(), Barrel(5).spent());

    let mut hold = Hold { cargo: vec!['a'] };
    hold.stow('b').stow('c');
    println!("{} {} {:?}", hold.count(), hold.first(), hold.empty());
}
