// `std::mem::take` of a slice that is borrowed: what is left in its place is
// an empty slice, the default of `&[T]` and of `&mut [T]`. It is how a
// `&mut [T]` that is kept in a struct is cut up, a piece at a time.

struct Ledger<'a> {
    free: &'a mut [u32],
    claimed: usize,
}

impl<'a> Ledger<'a> {
    // the next `count` entries, which whoever asks may keep
    fn claim(&mut self, count: usize) -> &'a mut [u32] {
        let all = std::mem::take(&mut self.free);
        let (head, rest) = all.split_at_mut(count);
        self.free = rest;
        self.claimed += count;
        head
    }

    fn enter(&mut self, amounts: &[u32]) {
        let all = std::mem::take(&mut self.free);
        let (head, rest) = all.split_at_mut(amounts.len());
        head.copy_from_slice(amounts);
        self.free = rest;
        self.claimed += amounts.len();
    }
}

struct Reading<'a> {
    unread: &'a [u8],
}

impl<'a> Reading<'a> {
    fn word(&mut self) -> &'a [u8] {
        let all = std::mem::take(&mut self.unread);
        let end = all.iter().position(|byte| *byte == b' ').unwrap_or(all.len());
        let (word, rest) = all.split_at(end);
        self.unread = if rest.is_empty() { rest } else { &rest[1..] };
        word
    }
}

fn first_half<'a>(of: &mut &'a mut [i32]) -> &'a mut [i32] {
    let all = std::mem::take(of);
    let (head, rest) = all.split_at_mut(all.len() / 2);
    *of = rest;
    head
}

fn main() {
    let mut pages = [0u32; 8];
    {
        let mut ledger = Ledger { free: &mut pages, claimed: 0 };
        ledger.enter(&[5, 6]);
        let first = ledger.claim(1);
        let second = ledger.claim(3);
        first[0] = 70;
        second[2] = 90;
        ledger.free[0] = 11;
        println!("{} claimed, {} free", ledger.claimed, ledger.free.len());
        let nothing = std::mem::take(&mut ledger.free);
        println!("{} taken, {} left", nothing.len(), ledger.free.len());
    }
    println!("{:?}", pages);

    let line = b"heave away haul";
    let mut reading = Reading { unread: line };
    let mut words = Vec::new();
    while !reading.unread.is_empty() {
        words.push(String::from_utf8(reading.word().to_vec()).unwrap());
    }
    println!("{:?} {:?}", words, reading.unread);

    // in a variable, and through a `&mut` to one
    let mut soundings = [4, 9, 2, 7, 6];
    let mut left: &mut [i32] = &mut soundings;
    let head = first_half(&mut left);
    head[0] += 100;
    left[0] += 200;
    let all = std::mem::take(&mut left);
    println!("{:?} {:?} {:?}", head, all, left);
    println!("{:?}", soundings);

    let depths = vec![3, 1, 4];
    let mut shown: &[i32] = &depths;
    let was = std::mem::take(&mut shown);
    println!("{:?} {:?} {}", was, shown, shown.is_empty());

    // the default of each, asked for by name
    let mut name: &str = "fathom";
    let old = std::mem::take(&mut name);
    let empty: &[u8] = Default::default();
    let none: Option<&[i32]> = None;
    println!("{:?} {:?} {:?} {:?}", old, name, empty, none.unwrap_or_default());
}
