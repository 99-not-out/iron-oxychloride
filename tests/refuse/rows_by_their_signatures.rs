// What a Vec leads to is no function of the path `Vec`; and `join` and
// `concat` are there for the rows that the library has an impl for.

fn a_slices_own(rows: Vec<Vec<u8>>) -> usize {
    rows.iter().map(Vec::first).count()
}

fn a_slices_own_called(row: &Vec<u8>) -> Option<&u8> {
    Vec::first(row)
}

fn joined_lent_strings(words: &[&String]) -> String {
    words.join(",")
}

fn joined_twice_lent(words: &[&&str]) -> String {
    words.join(",")
}

fn put_together_chars(letters: &[char]) -> String {
    letters.concat()
}

fn put_together_lent_rows(rows: &[&Vec<u8>]) -> Vec<u8> {
    rows.concat()
}

fn main() {}
