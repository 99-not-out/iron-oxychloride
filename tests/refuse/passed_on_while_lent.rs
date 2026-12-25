// A `&mut` that is passed on where a reference is wanted is not given away:
// what it refers to is lent anew, for as long as the one it is passed to
// keeps it. So nothing that was lent through it before may be in use after.
// Where no reference is asked for by name, it is given away, and that is no
// better.

struct Forme<'a> {
    lines: &'a mut Vec<u32>,
}

struct Chase<'a>(&'a mut Vec<u32>);

struct Press {
    pulls: u32,
}

impl Press {
    fn stamp(&mut self, lines: &mut Vec<u32>) {
        self.pulls += 1;
        lines.push(self.pulls);
    }
}

fn ink(lines: &mut Vec<u32>) {
    lines.push(0);
}

fn count(lines: &Vec<u32>) -> usize {
    lines.len()
}

fn inked_count(lines: &mut Vec<u32>) -> usize {
    lines.push(0);
    lines.len()
}

fn lock_up(galley: &mut Vec<u32>, proof: &mut Vec<u32>) {
    galley.push(proof.len() as u32);
    proof.clear();
}

fn pull(galley: &mut Vec<u32>, proof: &Vec<u32>) {
    galley.push(proof.len() as u32);
}

fn read_then_inked(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    ink(lines);
    *first
}

fn set_then_inked(lines: &mut Vec<u32>) {
    let first = &mut lines[0];
    ink(lines);
    *first += 1;
}

fn set_then_counted(lines: &mut Vec<u32>) {
    let first = &mut lines[0];
    count(lines);
    *first += 1;
}

fn twice_over(lines: &mut Vec<u32>) {
    lock_up(lines, lines);
}

fn written_and_read(lines: &mut Vec<u32>) {
    pull(lines, lines);
}

fn named_with_its_type(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let again: &mut Vec<u32> = lines;
    again.push(1);
    *first
}

fn given_away(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let gone = lines;
    gone.push(1);
    *first
}

fn put_in_a_forme(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let forme = Forme { lines: lines };
    forme.lines.push(1);
    *first
}

fn wedged_in_a_chase(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let chase = Chase(lines);
    chase.0.push(1);
    *first
}

fn out_of_a_forme(forme: &mut Forme) -> u32 {
    let first = &forme.lines[0];
    ink(forme.lines);
    *first
}

fn of_its_own() -> u32 {
    let mut own = vec![3u32];
    let lines = &mut own;
    let first = &lines[0];
    ink(lines);
    *first
}

fn lent_on_and_used(lines: &mut Vec<u32>) {
    let again: &mut Vec<u32> = lines;
    lines.push(1);
    again.push(2);
}

fn kept_in_a_chase(lines: &mut Vec<u32>) {
    let chase = Chase(lines);
    lines.push(1);
    chase.0.push(2);
}

fn inside_another_call(lines: &mut Vec<u32>, sizes: &mut Vec<usize>) {
    let first = &lines[0];
    sizes.push(inked_count(lines));
    println!("{}", first);
}

fn swapped(lines: &mut Vec<u32>, spare: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    std::mem::swap(lines, spare);
    *first
}

fn stamped(press: &mut Press, lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    press.stamp(lines);
    *first
}

fn stamped_while_set(press: &mut Press, lines: &mut Vec<u32>) {
    let first = &mut lines[0];
    press.stamp(lines);
    *first += 1;
}

fn through_a_closure(lines: &mut Vec<u32>) -> u32 {
    let wet = |sheet: &mut Vec<u32>| sheet.push(1);
    let first = &lines[0];
    wet(lines);
    *first
}

fn pushed_with_itself(lines: &mut Vec<u32>) {
    lines.push({
        lines.clear();
        1
    });
}

fn stored_for_the_caller<'a>(lines: &'a mut Vec<u32>, slot: &mut &'a mut Vec<u32>) -> u32 {
    let first = &lines[0];
    *slot = lines;
    *first
}

fn taken_after<'a>(lines: &'a mut Vec<String>, early: bool) -> &'a str {
    let first = lines[0].as_str();
    if early {
        return first;
    }
    let all = std::mem::take(lines);
    drop(all);
    ""
}

fn given_away_after<'a>(lines: &'a mut String, early: bool) -> &'a mut String {
    let first = &mut *lines;
    if early {
        return first;
    }
    let gone = lines;
    gone
}

// It is given away wherever nothing asks for a reference by name: to a `let`
// whose type is left blank, to a pair, to a list.
fn given_to_a_blank(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let gone: _ = lines;
    gone.push(1);
    *first
}

fn given_to_a_pair(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let pair = (lines, 1);
    pair.0.push(pair.1);
    *first
}

fn given_to_a_list(lines: &mut Vec<u32>) -> u32 {
    let first = &lines[0];
    let all = vec![lines];
    println!("{}", all.len());
    *first
}

fn main() {
    let mut lines = vec![1u32, 2];
    let mut spare = vec![9u32];
    let mut press = Press { pulls: 0 };
    read_then_inked(&mut lines);
    set_then_inked(&mut lines);
    set_then_counted(&mut lines);
    twice_over(&mut lines);
    written_and_read(&mut lines);
    named_with_its_type(&mut lines);
    given_away(&mut lines);
    put_in_a_forme(&mut lines);
    wedged_in_a_chase(&mut lines);
    of_its_own();
    lent_on_and_used(&mut lines);
    kept_in_a_chase(&mut lines);
    swapped(&mut lines, &mut spare);
    stamped(&mut press, &mut lines);
    stamped_while_set(&mut press, &mut lines);
    through_a_closure(&mut lines);
    pushed_with_itself(&mut lines);
    given_to_a_blank(&mut lines);
    given_to_a_pair(&mut lines);
    given_to_a_list(&mut lines);
}
