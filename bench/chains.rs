// Sums that go through iterator adaptors and closures: zip, filter, map,
// fold and the rest, over a Vec<u32>.

const READINGS: u32 = 1_000_000;
const PASSES: u32 = 60;

fn main() {
    let depths: Vec<u32> = (0..READINGS).map(|i| (i * 37 + 13) % 1000).collect();
    let mut climbs: u64 = 0;
    let mut deepest = 0;
    let mut shallow = 0;
    for pass in 0..PASSES {
        climbs += depths
            .iter()
            .zip(depths.iter().skip(1))
            .filter(|(before, after)| before < after)
            .map(|(before, after)| (after - before) as u64)
            .sum::<u64>();
        deepest = depths
            .iter()
            .enumerate()
            .fold(0, |best, (at, depth)| if *depth + pass > depths[best] { at } else { best });
        shallow += depths.iter().filter(|depth| **depth < 100 + pass).count();
    }
    let squares: u64 = depths.iter().take(1000).map(|depth| (*depth as u64) * (*depth as u64)).sum();
    println!("{} {} {} {}", climbs, deepest, shallow, squares);
}
