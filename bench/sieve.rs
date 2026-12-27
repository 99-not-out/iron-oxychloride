// The primes below a limit, struck out of a Vec<bool>: indexing and integer
// loops.

const LIMIT: usize = 20_000_000;

fn main() {
    let mut struck = vec![false; LIMIT + 1];
    let mut count = 0u32;
    let mut sum: u64 = 0;
    let mut last = 0;
    for n in 2..=LIMIT {
        if !struck[n] {
            count += 1;
            sum += n as u64;
            last = n;
            let mut multiple = n * n;
            while multiple <= LIMIT {
                struck[multiple] = true;
                multiple += n;
            }
        }
    }
    println!("{} primes up to {}, the last {}, adding up to {}", count, LIMIT, last, sum);
}
