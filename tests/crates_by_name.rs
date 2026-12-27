// The library's crates can be asked for by name, and given another name
// while they are: what is in them is then reached through that name as well.
extern crate alloc as heap;
extern crate core;
extern crate std as base;
#[macro_use]
extern crate alloc;

mod locker {
    // (a crate that is asked for inside a module is named there)
    extern crate alloc as stowage;

    pub fn coils(fathoms: &[u32]) -> stowage::vec::Vec<stowage::string::String> {
        fathoms.iter().map(|f| alloc::format!("{f} fathoms")).collect()
    }
}

fn main() {
    let lines: heap::vec::Vec<u32> = alloc::vec![12, 30, 7];
    let longest = base::cmp::max(lines[0], lines[1]);
    let named = base::string::String::from("log line");
    println!("{} lines, the longest of {} fathoms", lines.len(), longest);
    println!("{} is {} long", named, core::cmp::min(named.len(), 99));
    println!("{:?}", locker::coils(&lines));

    let mut tally: base::collections::BTreeMap<&str, u32> = base::collections::BTreeMap::new();
    tally.insert("lead line", 20);
    tally.insert("log line", 150);
    let all: u32 = tally.values().sum();
    println!("{} fathoms in {} coils", all, vec![0u8; tally.len()].len());
    println!("{}", heap::string::ToString::to_string(&all));
}
