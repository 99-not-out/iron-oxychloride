// What a slice can be cut into, and what else can be done to one or asked of
// one: by where an element passes, by its ends, by its order.

#[derive(Debug, Clone, PartialEq)]
struct Crate {
    fruit: String,
    kilos: u32,
}

fn stock() -> Vec<Crate> {
    [
        ("apple", 12),
        ("fig", 3),
        ("quince", 7),
        ("plum", 7),
        ("pear", 20),
    ]
    .iter()
    .map(|&(fruit, kilos)| Crate {
        fruit: fruit.to_string(),
        kilos,
    })
    .collect()
}

struct Loud(&'static str);

impl Drop for Loud {
    fn drop(&mut self) {
        print!("[{}] ", self.0);
    }
}

fn main() {
    // ---- where an element passes
    let row = [3, 1, 0, 4, 1, 0, 0, 5];
    println!("{:?}", row.split(|n| *n == 0).collect::<Vec<_>>());
    println!("{:?}", row.split_inclusive(|n| *n == 0).collect::<Vec<_>>());
    println!("{:?}", row.rsplit(|n| *n == 0).collect::<Vec<_>>());
    println!("{:?}", row.splitn(2, |n| *n == 0).collect::<Vec<_>>());
    println!("{:?}", row.rsplitn(2, |n| *n == 0).collect::<Vec<_>>());
    println!(
        "{:?} {:?}",
        row.split(|n| *n == 0).next_back(),
        row.splitn(0, |n| *n == 0).count()
    );
    let none: [i32; 0] = [];
    println!(
        "{} {}",
        none.split(|_| true).count(),
        none.split_inclusive(|_| true).count()
    );
    println!(
        "{:?}",
        [1, 0].split_inclusive(|n| *n == 0).collect::<Vec<_>>()
    );
    println!(
        "{:?}",
        b"key=value=more"
            .splitn(2, |b| *b == b'=')
            .map(|p| p.len())
            .collect::<Vec<_>>()
    );

    let mut cut = [1, 2, 0, 3, 0, 4];
    for (at, part) in cut.split_mut(|n| *n == 0).enumerate() {
        part[0] = at * 10;
    }
    println!("{cut:?}");
    for part in cut.split_inclusive_mut(|n| *n == 0) {
        part.reverse();
    }
    println!("{cut:?}");

    println!(
        "{:?}",
        [1, 1, 2, 3, 3, 3]
            .chunk_by(|a, b| a == b)
            .collect::<Vec<_>>()
    );
    println!(
        "{:?}",
        [1, 2, 3, 2, 5, 1]
            .chunk_by(|a, b| a <= b)
            .rev()
            .collect::<Vec<_>>()
    );
    let mut grown = [1, 2, 3, 2, 5, 1];
    grown.chunk_by_mut(|a, b| a <= b).for_each(|run| run[0] = 0);
    println!("{grown:?}");

    // ---- so many at a time, from the end
    println!("{:?}", row.rchunks_exact(3).collect::<Vec<_>>());
    let mut wide = [1, 2, 3, 4, 5];
    for (at, part) in wide.rchunks_mut(2).enumerate() {
        part.fill(at);
    }
    println!("{wide:?}");
    for part in wide.rchunks_exact_mut(2) {
        part[1] = 9;
    }
    println!("{wide:?}");

    // ---- its ends
    let mut stocked = stock();
    if let Some((first, rest)) = stocked.split_first_mut() {
        first.kilos += rest.iter().map(|c| c.kilos).sum::<u32>();
        rest[0].fruit.push_str(" (dry)");
    }
    println!("{:?} {:?}", stocked[0], stocked[1].fruit);
    let mut numbers = [1, 2, 3];
    if let Some((last, rest)) = numbers.split_last_mut() {
        *last += rest[1];
        rest[0] = *last;
    }
    println!("{numbers:?} {:?}", none.clone().split_first_mut());
    println!(
        "{:?} {:?}",
        numbers.split_at_checked(1),
        numbers.split_at_checked(4)
    );
    if let Some((left, right)) = numbers.split_at_mut_checked(2) {
        std::mem::swap(&mut left[0], &mut right[0]);
        left[1] = 8;
    }
    println!("{numbers:?}");
    println!(
        "{:?} {:?}",
        numbers.strip_prefix(&[5]),
        numbers.strip_prefix(&[5, 9])
    );
    println!(
        "{:?} {:?}",
        numbers.strip_suffix(&[8, 5]),
        row.strip_suffix(&row[7..])
    );

    // ---- found, where it is in order
    let crates = {
        let mut crates = stock();
        crates.sort_by_key(|c| c.kilos);
        crates
    };
    println!("{:?}", crates.binary_search_by(|c| c.kilos.cmp(&7)));
    println!("{:?}", crates.binary_search_by_key(&12, |c| c.kilos));
    println!("{:?}", crates.binary_search_by_key(&13, |c| c.kilos));
    println!("{:?}", [1, 1, 1, 1, 1].binary_search_by(|n| n.cmp(&1)));
    println!(
        "{} {}",
        crates.is_sorted_by_key(|c| c.kilos),
        crates.is_sorted_by(|a, b| a.kilos < b.kilos)
    );

    let mut heap = [9, 4, 7, 1, 8, 3];
    let (below, middle, above) = heap.select_nth_unstable(2);
    below.sort();
    above.sort();
    println!("{below:?} {middle} {above:?}");
    let (_, most, _) = heap.select_nth_unstable_by(0, |a, b| b.cmp(a));
    println!("{most}");
    let mut words = ["fig", "apple", "plum"];
    println!("{}", words.select_nth_unstable_by_key(1, |w| w.len()).1);

    // ---- filled, copied and swapped
    let mut next = 0;
    let mut steps = [0; 5];
    steps.fill_with(|| {
        next += 3;
        next
    });
    println!("{steps:?}");
    steps.copy_within(1..4, 0);
    println!("{steps:?}");
    steps.copy_within(..2, 3);
    println!("{steps:?}");
    let mut others = [1, 2, 3, 4, 5];
    steps[..2].swap_with_slice(&mut others[3..]);
    println!("{steps:?} {others:?}");

    // ---- bytes that are text
    let mut greeting = *b"Hello, 7!";
    println!(
        "{} {}",
        greeting.is_ascii(),
        greeting.eq_ignore_ascii_case(b"hELLO, 7!")
    );
    println!("{:?}", String::from_utf8(greeting.to_ascii_uppercase()));
    greeting.make_ascii_lowercase();
    println!(
        "{:?} {:?}",
        std::str::from_utf8(&greeting),
        b"\t a b \n".trim_ascii()
    );
    println!(
        "{:?} {:?}",
        b" x ".trim_ascii_start(),
        b" x ".trim_ascii_end()
    );

    // ---- a Vec
    let mut held = vec![1, 1, 2, 12, 22, 3];
    held.dedup_by_key(|n| *n % 10);
    println!("{held:?}");
    let mut names = vec!["Ash", "ash", "Elm", "ELM", "oak"];
    names.dedup_by(|a, b| a.eq_ignore_ascii_case(b));
    println!("{names:?}");
    let mut crates = stock();
    crates.dedup_by(|a, b| {
        let same = a.kilos == b.kilos;
        if same {
            b.fruit = format!("{}/{}", b.fruit, a.fruit);
        }
        same
    });
    crates.retain_mut(|c| {
        c.kilos *= 2;
        c.kilos > 10
    });
    println!(
        "{}",
        crates
            .iter()
            .map(|c| format!("{} {}", c.fruit, c.kilos))
            .collect::<Vec<_>>()
            .join(", ")
    );
    let mut small = vec![5, 6, 7, 8];
    small.retain_mut(|n| {
        *n += 1;
        *n % 3 != 0
    });
    println!(
        "{small:?} {:?} {:?}",
        small.pop_if(|n| *n > 8),
        small.pop_if(|n| *n > 8)
    );
    small.resize_with(5, Default::default);
    println!("{small:?}");
    small.resize_with(1, || unreachable!());
    small.extend_from_within(..);
    small.extend_from_within(1..=1);
    println!("{small:?}");
    small.as_mut_slice()[1] = 40;
    let boxed: Box<[i32]> = small.into_boxed_slice();
    println!("{boxed:?} {}", boxed.len());
    println!("{:?}", vec![[1, 2], [3, 4]].into_flattened());
    let kept: &'static mut [i32] = vec![1, 2, 3].leak();
    kept[0] = 7;
    println!("{kept:?} {:?}", held.try_reserve(10));
    if let Err(e) = held.try_reserve(usize::MAX) {
        println!("{e} / {e:?}");
    }

    let mut loud = vec![Loud("a"), Loud("bb"), Loud("cc"), Loud("d")];
    loud.dedup_by_key(|l| l.0.len());
    println!("deduplicated");
    loud.retain_mut(|l| l.0 != "a");
    println!("retained");
    loud.resize_with(4, || Loud("new"));
    loud.pop_if(|l| l.0 == "new");
    println!("popped");
}
