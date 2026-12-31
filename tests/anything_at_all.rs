// `dyn Any`: a value of any type, which can be asked which type that is and
// taken for one of it; and what a panic carries, which is such a value.

use std::any::{Any, TypeId};
use std::collections::HashMap;
use std::fmt::Display;
use std::panic;

#[derive(Debug, Clone, PartialEq)]
struct Kettle {
    litres: u8,
}

#[derive(Debug, PartialEq)]
enum Drink {
    Tea,
    Water(u32),
}

struct Pair<A, B>(A, B);

fn name_of(thing: &dyn Any) -> String {
    if let Some(n) = thing.downcast_ref::<i32>() {
        format!("an i32, {n}")
    } else if let Some(n) = thing.downcast_ref::<u8>() {
        format!("a u8, {n}")
    } else if let Some(text) = thing.downcast_ref::<&str>() {
        format!("a &str, {text}")
    } else if let Some(text) = thing.downcast_ref::<String>() {
        format!("a String, {text}")
    } else if let Some(kettle) = thing.downcast_ref::<Kettle>() {
        format!("a kettle of {}", kettle.litres)
    } else if let Some(Drink::Water(ml)) = thing.downcast_ref() {
        format!("{ml} ml of water")
    } else if thing.is::<Vec<u8>>() {
        "bytes".to_string()
    } else if thing.is::<Pair<i32, bool>>() {
        "a pair".to_string()
    } else {
        "something else".to_string()
    }
}

// The usual way to ask an object of a trait what is behind it.
trait Component: Any {
    fn label(&self) -> String;
    fn as_any(&self) -> &dyn Any;
    fn as_any_mut(&mut self) -> &mut dyn Any;
}

#[derive(Debug)]
struct Counter(u32);

impl Component for Counter {
    fn label(&self) -> String {
        format!("counter {}", self.0)
    }
    fn as_any(&self) -> &dyn Any {
        self
    }
    fn as_any_mut(&mut self) -> &mut dyn Any {
        self
    }
}

impl Component for u64 {
    fn label(&self) -> String {
        format!("plain {self}")
    }
    fn as_any(&self) -> &dyn Any {
        self
    }
    fn as_any_mut(&mut self) -> &mut dyn Any {
        self
    }
}

// A value of each type, by the type.
#[derive(Default)]
struct Shelf {
    held: HashMap<TypeId, Box<dyn Any>>,
}

impl Shelf {
    fn put<T: 'static>(&mut self, value: T) -> Option<T> {
        self.held
            .insert(TypeId::of::<T>(), Box::new(value))
            .and_then(|old| old.downcast().ok())
            .map(|old| *old)
    }
    fn get<T: 'static>(&self) -> Option<&T> {
        self.held.get(&TypeId::of::<T>())?.downcast_ref()
    }
    fn change<T: Any>(&mut self) -> Option<&mut T> {
        self.held
            .get_mut(&TypeId::of::<T>())
            .and_then(|held| held.downcast_mut::<T>())
    }
}

fn shown<T: Any + Display>(value: &T) -> String {
    let any = value as &dyn Any;
    match any.downcast_ref::<String>() {
        Some(text) => format!("{text:?}"),
        None => value.to_string(),
    }
}

struct Loud(&'static str);

impl Drop for Loud {
    fn drop(&mut self) {
        println!("dropped {}", self.0);
    }
}

fn payload<F: FnOnce() + panic::UnwindSafe>(f: F) -> String {
    let payload = panic::catch_unwind(f).unwrap_err();
    if let Some(text) = payload.downcast_ref::<&'static str>() {
        format!("&str: {text}")
    } else if let Some(text) = payload.downcast_ref::<String>() {
        format!("String: {text}")
    } else {
        format!("{payload:?}")
    }
}

fn main() {
    // ---- which it is
    let things: Vec<Box<dyn Any>> = vec![
        Box::new(5),
        Box::new(5u8),
        Box::new("five"),
        Box::new(String::from("cinq")),
        Box::new(Kettle { litres: 2 }),
        Box::new(Drink::Water(5)),
        Box::new(Drink::Tea),
        Box::new(vec![5u8]),
        Box::new(vec![5i8]),
        Box::new(Pair(1, true)),
        Box::new(Pair(true, 1)),
    ];
    for thing in &things {
        println!("{}", name_of(thing.as_ref()));
    }
    println!("{} {}", name_of(&7), name_of(&Kettle { litres: 1 }));
    println!(
        "{:?} {}",
        things[0],
        things.iter().filter(|t| t.is::<Drink>()).count()
    );

    // ---- changed, and taken out
    let mut held: Box<dyn Any> = Box::new(10i64);
    if let Some(n) = held.downcast_mut::<i64>() {
        *n += 5;
    }
    println!("{:?}", held.downcast_ref::<i64>());
    println!("{:?}", held.downcast_mut::<i32>());
    let held = match held.downcast::<i32>() {
        Ok(_) => unreachable!(),
        Err(held) => held,
    };
    println!("{}", *held.downcast::<i64>().unwrap() + 1);
    let mut kettle = Kettle { litres: 1 };
    let lent: &mut dyn Any = &mut kettle;
    lent.downcast_mut::<Kettle>().unwrap().litres = 3;
    println!("{kettle:?}");
    let mut plain = 1u16;
    let lent: &mut dyn Any = &mut plain;
    *lent.downcast_mut::<u16>().unwrap() += 1;
    println!("{plain}");

    // ---- behind a trait of our own
    let mut parts: Vec<Box<dyn Component>> = vec![Box::new(Counter(1)), Box::new(40u64)];
    for part in parts.iter_mut() {
        if let Some(counter) = part.as_any_mut().downcast_mut::<Counter>() {
            counter.0 += 1;
        } else if let Some(n) = part.as_any_mut().downcast_mut::<u64>() {
            *n += 2;
        }
    }
    for part in &parts {
        println!("{} {}", part.label(), part.as_any().is::<Counter>());
    }

    // ---- by the type
    let mut shelf = Shelf::default();
    println!("{:?} {:?}", shelf.put(1u8), shelf.put("one"));
    println!("{:?} {:?}", shelf.put(2u8), shelf.put(vec![1.5]));
    if let Some(v) = shelf.change::<Vec<f64>>() {
        v.push(2.5);
    }
    println!(
        "{:?} {:?} {:?}",
        shelf.get::<u8>(),
        shelf.get::<Vec<f64>>(),
        shelf.get::<i8>()
    );
    println!(
        "{} {}",
        TypeId::of::<u8>() == TypeId::of::<u8>(),
        TypeId::of::<u8>() == TypeId::of::<i8>()
    );
    println!(
        "{}",
        TypeId::of::<Kettle>() == Kettle { litres: 0 }.type_id()
    );
    println!("{} {}", shown(&"plain".to_string()), shown(&3));

    // ---- dropped as what they are
    {
        let _kept: Box<dyn Any> = Box::new(Loud("in a box"));
        let taken: Box<dyn Any> = Box::new(Loud("taken out"));
        if let Ok(loud) = taken.downcast::<Loud>() {
            println!("have {}", loud.0);
        }
        println!("nearly");
    }

    // ---- what a panic carries
    panic::set_hook(Box::new(|_| {}));
    println!("{}", payload(|| panic!("said")));
    println!("{}", payload(|| panic!("said {}", things_said())));
    println!("{}", payload(|| panic!()));
    println!(
        "{}",
        payload(|| {
            None::<u8>.unwrap();
        })
    );
    println!(
        "{}",
        payload(|| {
            None::<u8>.expect("one");
        })
    );
    println!(
        "{}",
        payload(|| {
            Err::<u8, _>("bad").unwrap();
        })
    );
    println!("{}", payload(|| assert!(things_said() == 2)));
    println!("{}", payload(|| assert!(things_said() == 2, "not two")));
    println!("{}", payload(|| assert_eq!(things_said(), 2)));
    println!("{}", payload(|| unreachable!()));
    println!(
        "{}",
        payload(|| {
            let _ = [1, 2][things_said() + 1];
        })
    );
    println!(
        "{}",
        payload(|| {
            let _ = 1 / (things_said() - 1);
        })
    );
    println!("{}", payload(|| panic::panic_any(Kettle { litres: 4 })));
    println!("{}", payload(|| panic::panic_any("said so")));
    println!(
        "{}",
        payload(|| panic::resume_unwind(Box::new(String::from("again"))))
    );
    let kettle = panic::catch_unwind(|| panic::panic_any(Kettle { litres: 4 })).unwrap_err();
    println!("{:?}", kettle.downcast::<Kettle>());
    let joined = std::thread::spawn(|| panic!("in a thread")).join();
    println!("{:?}", joined.unwrap_err().downcast_ref::<&str>());
    let _ = panic::take_hook();
}

fn things_said() -> usize {
    std::hint::black_box(1)
}
