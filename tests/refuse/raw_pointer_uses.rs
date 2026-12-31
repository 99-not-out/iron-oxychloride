// What is refused of raw pointers: to look behind one outside `unsafe`, to
// change through a `*const` what it is to, to move out of the place, a cast
// that is none, and one that another thread is given.

use std::thread;

struct Lamp {
    name: String,
    lit: bool,
}

fn looked_behind(lamp: &Lamp) -> bool {
    let at = lamp as *const Lamp;
    let next = at.add(1);
    (*at).lit || next.is_null()
}

fn changed(lamp: &mut Lamp) {
    let at = lamp as *const Lamp;
    unsafe {
        (*at).lit = true;
        let name = &mut (*at).name;
        name.clear();
    }
}

fn moved(lamp: &mut Lamp) -> String {
    let at: *mut Lamp = lamp;
    unsafe { (*at).name }
}

fn cast(height: &u8) -> bool {
    let at = height as *mut u8;
    at.is_null()
}

fn sent(lamp: &mut Lamp) {
    let at: *mut Lamp = lamp;
    let watch = thread::spawn(move || at.is_null());
    watch.join().unwrap();
}

fn main() {
    let mut lamp = Lamp { name: String::from("stern"), lit: false };
    changed(&mut lamp);
    sent(&mut lamp);
    println!("{} {}", looked_behind(&lamp), cast(&4));
    println!("{}", moved(&mut lamp));
}
