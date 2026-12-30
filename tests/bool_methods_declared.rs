// Every method that a bool has here, called as a method, by its path, and
// handed over as a value; with what is thrown away on the way dropped when
// Rust drops it.

struct Pennant(&'static str);

impl Drop for Pennant {
    fn drop(&mut self) {
        println!("    pennant {} struck", self.0);
    }
}

fn counted(calls: &mut u32) -> u32 {
    *calls += 1;
    *calls * 10
}

fn main() {
    let open = true;
    let shut = false;
    println!("{:?} {:?}", open.then_some(4), shut.then_some(4));
    println!("{:?} {:?}", open.then(|| "made"), shut.then(|| "made"));
    println!("{:?} {:?}", bool::then_some(open, 'a'), bool::then(shut, || 'b'));
    let mut calls = 0;
    let first = open.then(|| counted(&mut calls));
    let second = shut.then(|| counted(&mut calls));
    println!("{:?} {:?} {}", first, second, calls);
    let lit: Vec<Option<u8>> = vec![true, false, true].into_iter().map(|on| on.then_some(1)).collect();
    println!("{:?}", lit);
    let behind = &open;
    println!("{:?} {:?}", behind.then_some(2.5), (3 > 4).then_some("never"));
    let raised = open.then_some(Pennant("raised"));
    println!("  kept {}", raised.is_some());
    let lowered = shut.then_some(Pennant("not wanted"));
    println!("  kept {}", lowered.is_some());
    let late = shut.then(|| Pennant("never made"));
    println!("  kept {}", late.is_some());
    let name = String::from("ensign");
    let lent: Option<&str> = (name.len() > 2).then_some(name.as_str());
    println!("{:?}", lent);
}
