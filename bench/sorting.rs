// Numbers made, sorted and looked up: the library's sort and its binary
// search, over a Vec<u64>.

const NUMBERS: usize = 2_000_000;

fn main() {
    let mut seed: u64 = 7;
    let mut numbers: Vec<u64> = Vec::with_capacity(NUMBERS);
    for _ in 0..NUMBERS {
        seed = seed.wrapping_mul(6_103_515_625).wrapping_add(1_234_567);
        numbers.push((seed >> 20) % 100_000_000);
    }
    let unsorted_sum: u64 = numbers.iter().sum();
    numbers.sort();
    numbers.dedup();
    let mut found = 0u32;
    for wanted in 0..4_000_000u64 {
        if numbers.binary_search(&(wanted * 25)).is_ok() {
            found += 1;
        }
    }
    println!("{} {} {} {}", unsorted_sum, numbers.len(), numbers[numbers.len() / 2], found);
}
