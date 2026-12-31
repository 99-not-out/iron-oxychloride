// try_fold and its relatives, ControlFlow, what an iterator says of how many
// items are left, and whether what it gives is in order.
use std::ops::ControlFlow;

fn total(prices: &[&str]) -> Result<u32, std::num::ParseIntError> {
    prices
        .iter()
        .try_fold(0, |sum, text| text.parse::<u32>().map(|n| sum + n))
}

fn first_over(limit: i32, stock: &[i32]) -> ControlFlow<i32, usize> {
    stock.iter().try_fold(0, |seen, &n| {
        if n > limit {
            ControlFlow::Break(n)
        } else {
            ControlFlow::Continue(seen + 1)
        }
    })
}

fn hinted<I: Iterator>(what: &str, it: I) {
    let (least, most) = it.size_hint();
    println!("{what}: at least {least}, at most {most:?}");
}

fn main() {
    println!("{:?}", total(&["12", "30", "8"]));
    println!(
        "{:?}",
        total(&["12", "thirty", "8"]).map_err(|e| e.to_string())
    );

    // what stops it has been taken, and what comes after has not
    let mut barrels = [40u8, 90, 100, 60, 7].iter();
    let filled = barrels.try_fold(0u8, |sum, &litres| sum.checked_add(litres));
    println!(
        "{filled:?}, and {:?} left",
        barrels.clone().collect::<Vec<_>>()
    );
    println!(
        "{:?}",
        barrels.try_fold(0u8, |sum, &litres| sum.checked_add(litres))
    );

    println!(
        "{:?} {:?}",
        first_over(9, &[3, 8, 12, 5]),
        first_over(20, &[3, 8, 12])
    );
    let mut steps = (1..=5).into_iter();
    println!(
        "{:?}",
        steps.try_rfold(100, |left, n| if left > 90 { Some(left - n) } else { None })
    );

    let mut read = Vec::new();
    let outcome = ["ash", "elm", "", "oak"].iter().try_for_each(|name| {
        if name.is_empty() {
            return Err(format!("no name after {}", read.len()));
        }
        read.push(*name);
        Ok(())
    });
    println!("{outcome:?} {read:?}");
    let all: Option<()> = (0..3).try_for_each(|n| (n < 3).then_some(()));
    println!("{all:?}");

    let stopped = first_over(9, &[3, 12]);
    println!(
        "{} {} {:?} {:?}",
        stopped.is_break(),
        stopped.is_continue(),
        stopped.break_value(),
        stopped.continue_value()
    );
    let on: ControlFlow<String, i32> = ControlFlow::Continue(4);
    println!(
        "{:?}",
        on.clone().map_continue(|n| n * 2).map_break(|s| s.len())
    );
    match on {
        ControlFlow::Continue(n) if n > 3 => println!("on, with {n}"),
        other => println!("{other:?}"),
    }

    let trees = vec!["ash", "elm", "oak", "yew", "fir"];
    hinted("a row", trees.iter());
    hinted("filtered", trees.iter().filter(|t| t.len() > 2));
    hinted("mapped", trees.iter().map(|t| t.len()));
    hinted("chained", trees.iter().chain(&["fig"]));
    hinted(
        "chained and filtered",
        trees.iter().chain(trees.iter().filter(|t| t.len() > 2)),
    );
    hinted("zipped", trees.iter().zip(1..));
    hinted(
        "the first few",
        trees.iter().filter(|t| t.len() > 2).take(3),
    );
    hinted("without the first", trees.iter().skip(2));
    hinted("in strides", trees.iter().step_by(2));
    hinted("while", trees.iter().take_while(|t| t.len() > 2));
    hinted("without end", 0u64..);
    hinted("nothing", std::iter::empty::<i32>());
    hinted("one", std::iter::once(3));
    hinted("an option", Some(3).into_iter());
    hinted("again and again", std::iter::repeat(1));
    hinted("a few of those", std::iter::repeat(1).take(4));
    hinted("round and round", trees.iter().cycle());
    hinted("from a function", std::iter::from_fn(|| Some(1)));
    let mut looked = trees.iter().peekable();
    looked.next();
    looked.peek();
    hinted("looked at", looked);

    println!(
        "{} {}",
        [1, 2, 2, 9].iter().is_sorted(),
        [1, 3, 2].iter().is_sorted()
    );
    println!("{} {}", (0..4).is_sorted(), "zebra".chars().is_sorted());
    println!("{}", trees.iter().is_sorted_by_key(|t| t.len()));
    println!("{}", [9, 5, 1].iter().is_sorted_by(|a, b| a > b));
    println!("{}", [0.5, f64::NAN, 1.0].iter().is_sorted());
    println!("{}", std::iter::empty::<i32>().is_sorted());

    // from both ends of what had only one
    let mut nested = vec![vec![1, 2], vec![], vec![3, 4, 5]]
        .into_iter()
        .flatten();
    println!(
        "{:?} {:?} {:?}",
        nested.next_back(),
        nested.next(),
        nested.next_back()
    );
    println!("{:?}", nested.collect::<Vec<_>>());
    let backwards: String = ["ab", "cd"].iter().flat_map(|s| s.chars()).rev().collect();
    println!("{backwards}");
    let mut ends = [1, 2, 3].iter().peekable();
    println!("{:?}", ends.peek().copied());
    let last = ends.next_back();
    println!("{:?} {:?} {}", last, ends.next_back(), ends.len());
    println!("{:?} {:?}", ends.next_back(), ends.next());
}
