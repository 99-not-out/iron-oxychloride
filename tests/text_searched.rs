// Looking for a text in a text: every way of asking has to agree with looking
// at each place in turn.

fn by_hand(text: &str, wanted: &str) -> Vec<usize> {
    text.char_indices()
        .map(|(at, _)| at)
        .chain([text.len()])
        .filter(|&at| text.as_bytes()[at..].starts_with(wanted.as_bytes()))
        .collect()
}

/// A text of `len` letters out of few, so that what is looked for is often
/// nearly there.
fn knotted(len: usize, seed: &mut u32, letters: &[char]) -> String {
    (0..len)
        .map(|_| {
            *seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
            letters[(*seed >> 16) as usize % letters.len()]
        })
        .collect()
}

fn check(text: &str, wanted: &str) -> usize {
    let places = by_hand(text, wanted);
    assert_eq!(
        text.find(wanted),
        places.first().copied(),
        "{wanted:?} in {text:?}"
    );
    assert_eq!(
        text.rfind(wanted),
        places.last().copied(),
        "{wanted:?} in {text:?}"
    );
    assert_eq!(text.contains(wanted), !places.is_empty());
    assert_eq!(text.starts_with(wanted), places.first() == Some(&0));
    let apart: Vec<usize> = text.match_indices(wanted).map(|(at, _)| at).collect();
    assert!(apart.iter().all(|at| places.contains(at)));
    assert_eq!(text.split(wanted).count(), apart.len() + 1);
    assert_eq!(text.split(wanted).collect::<Vec<_>>().join(wanted), text);
    assert_eq!(text.replace(wanted, wanted), text);
    apart.len()
}

fn main() {
    let mut seed = 7;
    let mut found = 0;
    for letters in [&['a', 'b'][..], &['a', 'é', '≈', '🚢'], &['o']] {
        for len in [0, 1, 2, 3, 7, 40] {
            for size in 1..5 {
                let text = knotted(len, &mut seed, letters);
                let wanted = knotted(size, &mut seed, letters);
                found += check(&text, &wanted);
                found += check(&text[..], &text);
                // a part of a text, and a text that has room to grow
                let mut grown = String::with_capacity(200);
                grown.push_str(&text);
                grown.push_str(&wanted);
                found += check(&grown, &wanted);
            }
        }
    }
    println!("{found}");

    let log = "hawser, bowline, café, hawser: 🚢 hawser";
    println!("{:?} {:?}", log.find("hawser"), log.rfind("hawser"));
    println!("{:?} {:?}", log.find('é'), log.rfind(','));
    println!(
        "{:?} {:?}",
        log.find(|c: char| !c.is_ascii()),
        log.rfind(|c: char| !c.is_ascii())
    );
    println!(
        "{:?} {:?}",
        log.find(['🚢', ':']),
        log.rfind(&['b', 'é'][..])
    );
    println!("{:?} {:?} {:?}", log.find(""), log.rfind(""), "".find(""));
    println!(
        "{:?} {:?} {:?}",
        log.find("hawsers"),
        "".find("a"),
        "haw".find("hawser")
    );
    println!("{:?}", log[8..].find("hawser").map(|at| &log[8 + at..]));
    println!("{:?}", "aaaaa".match_indices("aa").collect::<Vec<_>>());
    println!("{:?}", "aaaaa".rmatch_indices("aa").collect::<Vec<_>>());
    println!("{:?}", "né".split("").collect::<Vec<_>>());
    println!("{}", log.replacen("hawser", "line", 2));
    println!("{:?}", log.rsplitn(2, "hawser").collect::<Vec<_>>());
    // who is asked, and in what order
    let mut asked = String::new();
    let mut ask = |c: char, stop: char| {
        asked.push(c);
        c == stop
    };
    let first = log.find(|c| ask(c, ','));
    let last = log.rfind(|c| ask(c, ':'));
    println!("{first:?} {last:?} {asked:?}");
    let mut asked = 0;
    let parts = log.split(|c: char| {
        asked += 1;
        c == ' '
    });
    let parts = parts.count();
    println!("{parts} {asked}");

    println!(
        "{} {} {}",
        log.len(),
        log.chars().count(),
        log.is_char_boundary(21)
    );
}
