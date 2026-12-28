// `sum` and `product` into an Option or a Result: what the Somes or the Oks
// hold is summed for as long as they come, and the first None or Err is the
// answer, after which the iterator is asked for nothing more.

use std::cell::Cell;
use std::num::ParseIntError;
use std::time::Duration;

fn tally(marks: &[&str]) -> Result<i32, ParseIntError> {
    marks.iter().map(|mark| mark.parse::<i32>()).sum()
}

fn volume(sides: &[Option<u64>]) -> Option<u64> {
    sides.iter().copied().product()
}

fn sounded(fathoms: i32) -> Result<i32, String> {
    if fathoms < 0 {
        Err(format!("{} is above the water", fathoms))
    } else {
        Ok(fathoms)
    }
}

fn twice_the_total(lines: &[&str]) -> Result<i64, ParseIntError> {
    let total = lines.iter().map(|line| line.trim().parse::<i64>()).sum::<Result<i64, _>>()?;
    Ok(total * 2)
}

fn main() {
    // into an Option
    let whole: Option<i32> = vec![Some(3), Some(4), Some(5)].into_iter().sum();
    let holed: Option<i32> = vec![Some(3), None, Some(5)].into_iter().sum();
    let empty: Option<i32> = Vec::<Option<i32>>::new().into_iter().sum();
    println!("{:?} {:?} {:?}", whole, holed, empty);
    println!("{:?} {:?} {:?}", volume(&[Some(2), Some(3), Some(7)]), volume(&[Some(2), None]), volume(&[]));
    println!("{:?}", [Some(1.5), Some(2.25)].into_iter().sum::<Option<f64>>());
    println!("{:?}", [Some(1.5f32), None].into_iter().product::<Option<f32>>());

    // into a Result
    println!("{:?}", tally(&["12", "30", "-2"]));
    println!("{:?}", tally(&[]));
    match tally(&["12", "x3", "9", ""]) {
        Ok(total) => println!("total {}", total),
        Err(why) => println!("no total: {}", why),
    }
    let depths: Result<i32, String> = [4, 9, 2].into_iter().map(sounded).sum();
    let aground: Result<i32, String> = [4, -1, 2, -7].into_iter().map(sounded).sum();
    println!("{:?} {:?}", depths, aground);
    let scaled = [2u8, 3, 5].iter().map(|n| n.checked_mul(2).ok_or("too wide")).product::<Result<u8, _>>();
    let burst = [2u8, 200, 5].iter().map(|n| n.checked_mul(2).ok_or("too wide")).product::<Result<u8, _>>();
    println!("{:?} {:?}", scaled, burst);
    println!("{:?} {:?}", twice_the_total(&[" 7", "8 ", "9"]), twice_the_total(&["7", "eight"]).is_err());

    // nothing is asked for after the first that fails
    let asked = Cell::new(0);
    let soundings = [Some(2), Some(9), None, Some(40), None];
    let short: Option<u32> = soundings
        .iter()
        .map(|sounding| {
            asked.set(asked.get() + 1);
            *sounding
        })
        .sum();
    println!("{:?} after {} of {}", short, asked.get(), soundings.len());
    let mut casts = [Ok(1), Err("snag"), Ok(5), Err("weed"), Ok(6)].into_iter();
    let first: Result<i32, &str> = casts.by_ref().sum();
    let second: Result<i32, &str> = casts.by_ref().product();
    println!("{:?} {:?} {:?}", first, second, casts.collect::<Vec<_>>());

    // what is held may be lent, or be an Option or a Result itself
    let chart = vec![10, 20, 30];
    let picked: Option<i32> = [0usize, 2, 1].iter().map(|&at| chart.get(at)).sum();
    let missed: Option<i32> = [0usize, 3].iter().map(|&at| chart.get(at)).sum();
    println!("{:?} {:?}", picked, missed);
    let nested: Option<Option<i32>> = vec![Some(Some(1)), Some(Some(2))].into_iter().sum();
    let inner: Option<Option<i32>> = vec![Some(Some(1)), Some(None), Some(Some(5))].into_iter().sum();
    let outer: Option<Option<i32>> = vec![Some(Some(1)), None, Some(None)].into_iter().sum();
    println!("{:?} {:?} {:?}", nested, inner, outer);
    let mixed: Result<Option<u8>, char> = vec![Ok(Some(1)), Ok(Some(2)), Ok(None), Err('x')].into_iter().sum();
    let stopped: Result<Option<u8>, char> = vec![Ok(Some(1)), Err('y'), Ok(None)].into_iter().sum();
    println!("{:?} {:?}", mixed, stopped);
    let watches: Option<Duration> = vec![Some(Duration::from_secs(90)), Some(Duration::from_millis(500))].into_iter().sum();
    println!("{:?}", watches);

    // and the sums that cannot fail are what they were
    let plain: i32 = chart.iter().sum();
    let wide: u64 = (1..=20u64).product();
    let mean = chart.iter().map(|&n| n as f64).sum::<f64>() / chart.len() as f64;
    let long: Duration = [Duration::from_secs(1), Duration::from_secs(2)].iter().sum();
    println!("{} {} {} {:?}", plain, wide, mean, long);
    println!("{} {}", (1..=4).sum::<u8>(), [0.5f32, 4.0].iter().product::<f32>());
}
