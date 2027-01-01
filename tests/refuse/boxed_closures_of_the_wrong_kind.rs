// A `Box<dyn FnOnce()>` is called once, and is handed to nobody who would call
// it again; a `Box<dyn FnMut()>` to nobody who would share it. And no box is a
// `fn` pointer.

fn again<F: Fn(u32) -> u32>(f: F) -> u32 {
    f(f(1))
}

fn changing(mut f: impl FnMut(u32, char)) {
    f(1, 'i');
}

fn used_up(f: Box<dyn FnOnce(u32) -> u32>) -> u32 {
    again(f)
}

fn changed(f: Box<dyn FnMut(u32) -> u32>) -> u32 {
    again(f)
}

fn used_up_by_changing(f: Box<dyn FnOnce(u32, char)>) {
    changing(f)
}

fn given_twice(f: Box<dyn FnMut(u32, char)>) {
    changing(f);
    changing(f);
}

fn main() {
    println!("{}", used_up(Box::new(|n| n + 1)));
    println!("{}", changed(Box::new(|n| n + 1)));
    used_up_by_changing(Box::new(|n, c| println!("{n} {c}")));
    given_twice(Box::new(|n, c| println!("{n} {c}")));
}
