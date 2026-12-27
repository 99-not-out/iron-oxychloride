// std::hint: a value that the compiler is asked to know nothing of is still
// the value, and a loop that waits says so and waits.

use std::hint::black_box;
use std::sync::atomic::{AtomicU32, Ordering};

struct Sealed {
    wax: String,
    pressed: u8,
}

impl Drop for Sealed {
    fn drop(&mut self) {
        println!("broke the {} seal, pressed {} times", self.wax, self.pressed);
    }
}

fn main() {
    let width: u32 = black_box(8);
    let narrow: i8 = black_box(-128);
    let weight = std::hint::black_box(2.5f64) * 4.0;
    let name = black_box(String::from("hidden"));
    let pair = black_box((3u64, 'x'));
    println!("{} {} {} {} {:?}", narrow >> (width - 7), weight, name, name.len(), pair);
    let kept = black_box(&name);
    println!("{}", kept);
    let letter = black_box(Sealed { wax: String::from("red"), pressed: 2 });
    println!("holding the {} one", letter.wax);
    drop(black_box(Sealed { wax: String::from("green"), pressed: 5 }));
    let turns = AtomicU32::new(0);
    while turns.fetch_add(1, Ordering::Relaxed) < 3 {
        std::hint::spin_loop();
    }
    println!("{}", turns.load(Ordering::Relaxed));
}
