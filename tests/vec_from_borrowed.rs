// `Vec::from` of what is borrowed is a copy of it, of the things themselves and not of
// references to them; of text, its bytes. And a slice can be had several times over.

#[derive(Debug, Clone, PartialEq)]
struct Flag(String);

impl Drop for Flag {
    fn drop(&mut self) {
        println!("struck {}", self.0);
    }
}

fn padded(bits: &[bool]) -> Vec<bool> {
    let mut p = Vec::from(bits);
    p.append(&mut vec![true]);
    p
}

fn doubled<T: Clone>(items: &[T]) -> Vec<T> {
    let mut all = Vec::from(items);
    all.extend_from_slice(items);
    all
}

fn main() {
    let bits = [true, false];
    println!("{:?} {:?}", padded(&bits), padded(&[]));

    let names = vec![String::from("fore"), String::from("aft")];
    let mut copy = Vec::from(&names[..]);
    copy[0].push('!');
    println!("{:?} {:?}", names, copy);

    let from_array_ref = Vec::from(&[1u8, 2, 3]);
    let from_array = Vec::from([String::from("x")]);
    let bytes = Vec::from("tide");
    let owned_bytes = Vec::from(String::from("ebb"));
    println!("{:?} {:?} {:?} {:?}", from_array_ref, from_array, bytes, owned_bytes);

    let mut source = [5u16, 6];
    let from_mut = Vec::from(&mut source[..]);
    source[0] = 50;
    let same: Vec<u8> = Vec::from(vec![9u8]);
    println!("{:?} {:?} {:?} {:?}", from_mut, source, same, doubled(&["a", "b"]));

    let via_into: Vec<u8> = (&[1u8, 2][..]).into();
    let cloned: Vec<String> = names.as_slice().into();
    let text_bytes: Vec<u8> = "ab".into();
    println!("{:?} {:?} {:?}", via_into, cloned, text_bytes);

    // each copy is a thing of its own, and is dropped as one
    {
        let flags = [Flag(String::from("red")), Flag(String::from("blue"))];
        let hoisted = Vec::from(&flags[..]);
        println!("{}", hoisted == flags);
        drop(hoisted);
        println!("copies gone");
    }

    let key = [1u8, 2];
    let empty: Vec<u8> = key.repeat(0);
    println!("{:?} {:?} {:?}", key.repeat(3), ["fore", "aft"][..1].repeat(2), empty);
    let row = vec![7u8, 8, 9];
    let round: Vec<u8> = row.iter().zip(key.repeat(2)).map(|(a, b)| a ^ b).collect();
    println!("{:?}", round);
    let twice = vec![(1u8, 'a'), (2, 'b')].repeat(2);
    println!("{:?} {}", twice, twice.capacity() >= 4);
}
