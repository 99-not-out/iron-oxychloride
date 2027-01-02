// What a thread's own values find of each other as the thread ends: one that
// had something to drop is gone once it was dropped, and any other stays.
use std::cell::{Cell, RefCell};
use std::panic::{catch_unwind, set_hook};
use std::thread;

thread_local! {
    static BERTHS: RefCell<Vec<u8>> = RefCell::new(vec![4, 9]);
    static TIDE: Cell<i32> = Cell::new(1);
    static WATCH: Watch = Watch { name: "watch", left: Cell::new(3) };
    static CONST: Watch = const { Watch { name: "const", left: Cell::new(8) } };
    static LATE: Watch = Watch { name: "late", left: Cell::new(0) };
}

struct Watch {
    name: &'static str,
    left: Cell<u8>,
}

impl Drop for Watch {
    fn drop(&mut self) {
        println!("{} is dropped, {} left", self.name, self.left.get());
        println!(
            "  berths {:?}",
            BERTHS.try_with(|berths| berths.borrow().len())
        );
        println!("  tide {:?}", TIDE.try_with(Cell::get));
        println!("  itself {:?}", WATCH.try_with(|watch| watch.left.get()));
        match CONST.try_with(|watch| watch.left.get()) {
            Ok(left) => println!("  const {left}"),
            Err(gone) => println!("  const {gone} | {gone:?}"),
        }
        if self.name == "late" {
            println!("  with {}", catch_unwind(|| BERTHS.with(|_| ())).is_err());
            println!("  set {}", catch_unwind(|| BERTHS.set(Vec::new())).is_err());
            println!("  take {}", catch_unwind(|| BERTHS.take()).is_err());
        }
    }
}

fn main() {
    set_hook(Box::new(|_| ()));
    thread::spawn(|| {
        LATE.with(|watch| watch.left.set(1));
        BERTHS.with_borrow_mut(|berths| berths.push(16));
        TIDE.set(-2);
        WATCH.with(|watch| watch.left.set(2));
        println!("the thread is over");
    })
    .join()
    .unwrap();

    // another thread has its own, whatever became of the first one's
    thread::spawn(|| println!("{:?}", BERTHS.try_with(|berths| berths.borrow().len())))
        .join()
        .unwrap();

    WATCH.with(|_| ());
    BERTHS.with(|_| ());
    println!("main is over");
}
