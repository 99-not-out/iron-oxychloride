// The associated types of an impl by the names that it gives them, `Self::Item`,
// in one another: whichever is written first.
trait Port {
    type Cargo;
    type Hold;
    type Log;
    fn load(&self) -> Self::Hold;
    fn log(&self) -> Self::Log;
}

struct Quay(u16);

impl Port for Quay {
    type Log = Result<Self::Hold, (Self::Cargo, usize)>;
    type Hold = Vec<Self::Cargo>;
    type Cargo = u16;
    fn load(&self) -> Self::Hold {
        (0..self.0).collect()
    }
    fn log(&self) -> Self::Log {
        if self.0 > 2 {
            Ok(self.load())
        } else {
            Err((self.0, 2))
        }
    }
}

struct Stack<T>(Vec<T>);

impl<T: Clone + 'static> IntoIterator for &Stack<T> {
    type Item = (usize, T);
    type IntoIter = Box<dyn Iterator<Item = Self::Item>>;
    fn into_iter(self) -> Self::IntoIter {
        Box::new(self.0.clone().into_iter().enumerate())
    }
}

impl<T> IntoIterator for Stack<T> {
    type IntoIter = std::vec::IntoIter<Self::Item>;
    type Item = T;
    fn into_iter(self) -> Self::IntoIter {
        self.0.into_iter()
    }
}

fn main() {
    println!(
        "{:?} {:?} {:?}",
        Quay(3).load(),
        Quay(3).log(),
        Quay(1).log()
    );
    let stack = Stack(vec!["a", "b"]);
    for (i, name) in &stack {
        println!("{i} {name}");
    }
    for name in stack {
        println!("{name}");
    }
}
