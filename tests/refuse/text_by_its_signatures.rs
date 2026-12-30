// What a method of text gives back holds what its signature says that it
// does: the text that it is a part of, and, where it is gone through later,
// what it is cut at as well. And a String has by its path what is its own,
// and not what is the `str`'s that it leads to.

fn parts_of_a_lost_line() {
    let parts = {
        let line = String::from("reed,rush");
        line.split(',')
    };
    println!("{}", parts.count());
}

fn cut_at_lost_text(line: &str) {
    let parts = {
        let by = String::from(", ");
        line.split(&by)
    };
    println!("{}", parts.count());
}

fn cut_at_lost_marks(line: &str) {
    let parts = {
        let marks = [',', ';'];
        line.rsplit(&marks[..])
    };
    println!("{}", parts.count());
}

fn counted_at_lost_marks(line: &str) -> usize {
    let found = {
        let mark = String::from("x");
        line.matches(mark.as_str())
    };
    found.count()
}

fn changed_while_gone_through() {
    let mut line = String::from("sedge");
    for c in line.chars() {
        line.push(c);
    }
}

fn emptied_while_a_part_is_held() {
    let mut line = String::from("  sedge");
    let halves = line.split_at(3);
    line.clear();
    println!("{:?}", halves);
}

fn bytes_of_a_string_that_is_gone() {
    let bytes = String::from("sedge").as_bytes();
    println!("{:?}", bytes);
}

fn used_after_it_became_bytes() {
    let line = String::from("sedge");
    let bytes = line.into_bytes();
    println!("{:?} {}", bytes, line);
}

fn by_the_wrong_type(line: &String) -> &str {
    String::trim(line)
}

fn handed_over_by_the_wrong_type(lines: &[String]) -> usize {
    lines.iter().map(String::trim_end).count()
}

fn a_lent_char(line: &str) -> Option<usize> {
    line.find(&'x')
}

// what is taken off both ends is one char or another: `aa` is found in
// different places of `aaa` from its two ends
fn text_off_both_ends(line: &str) -> &str {
    line.trim_matches("--")
}

fn a_number_off_both_ends(line: &str) -> &str {
    line.trim_matches(0)
}

fn main() {}
