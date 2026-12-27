// Words counted in a HashMap and ranked: strings, hashing and a sort.

use std::collections::HashMap;

const WORDS: u32 = 4_000_000;

fn next(seed: &mut u32) -> u32 {
    *seed = seed.wrapping_mul(1_220_703_125).wrapping_add(987_654_321);
    *seed >> 8
}

fn main() {
    let syllables = ["ka", "to", "mi", "re", "su", "no", "ha", "li", "ve", "do"];
    let mut seed: u32 = 2024;
    let mut counts: HashMap<String, u32> = HashMap::new();
    for _ in 0..WORDS {
        let parts = 1 + next(&mut seed) % 4;
        let mut word = String::new();
        for _ in 0..parts {
            let pick = next(&mut seed) as usize % syllables.len();
            word.push_str(syllables[pick]);
        }
        *counts.entry(word).or_insert(0) += 1;
    }
    let mut ranked: Vec<(&String, &u32)> = counts.iter().collect();
    ranked.sort_by(|a, b| b.1.cmp(a.1).then(a.0.cmp(b.0)));
    for (word, count) in ranked.iter().take(5) {
        println!("{} {}", word, count);
    }
    let letters: usize = counts.keys().map(|word| word.len()).sum();
    println!("{} different words, {} letters between them", counts.len(), letters);
}
