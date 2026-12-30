// A `where` of a method may ask something of `Self` that has a type parameter
// of the method's own in it.

trait Told<T> {
    fn told(&self) -> T;
}

struct Buoy(u8);

impl Told<u8> for Buoy {
    fn told(&self) -> u8 {
        self.0
    }
}

impl Told<String> for Buoy {
    fn told(&self) -> String {
        format!("buoy {}", self.0)
    }
}

trait Asked {
    fn asked<U>(&self) -> U
    where
        Self: Told<U>,
    {
        self.told()
    }

    fn both<U, V>(&self) -> (U, V)
    where
        Self: Told<U> + Told<V>;
}

impl Asked for Buoy {
    fn both<U, V>(&self) -> (U, V)
    where
        Self: Told<U> + Told<V>,
    {
        (Told::<U>::told(self), <Self as Told<V>>::told(self))
    }
}

// nothing implements it, and it is read all the same
#[allow(dead_code)]
trait Copied<E> {
    fn copied<'a, U: Copy + 'a>(self) -> Result<U, E>
    where
        Self: Sized + Into<Result<&'a U, E>>;
}

fn main() {
    let buoy = Buoy(7);
    println!("{} {}", buoy.asked::<u8>(), buoy.asked::<String>());
    let (number, text): (u8, String) = buoy.both();
    println!("{number} {text}");
}
