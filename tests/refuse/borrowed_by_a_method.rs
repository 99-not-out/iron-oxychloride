// A loan that is not written out with `&`: a method takes its receiver by
// reference, `v[i]` lends `v` to `Index::index`, `+=` on a `String` lends it
// to `add_assign`, and a `for` loop keeps what it goes over. Each function is
// a case of its own; those that Rust allows say so.

fn an_element_kept_while_more_is_pushed() {
    let mut hive = vec![10u32, 20];
    let first = &hive[0];
    hive.push(30);
    println!("{}", first);
}

fn pushed_through_one_name_while_lent_to_another() {
    let mut hive = vec![10u32];
    let keeper = &mut hive;
    hive.push(keeper.len() as u32);
}

fn the_index_reads_what_the_assignment_writes() {
    let mut hive = vec![10u32, 20];
    hive[hive.len() - 1] = 5;
    println!("{:?}", hive);
}

fn the_length_read_while_an_element_is_lent_out() {
    let mut hive = vec![10usize, 20];
    let first = &mut hive[0];
    let n = hive.len();
    *first = n;
}

fn two_elements_of_a_vector_lent_out() {
    let mut hive = vec![10u32, 20];
    let a = &mut hive[0];
    let b = &mut hive[1];
    *a += 1;
    *b += 1;
}

fn two_elements_of_an_array_lent_out() {
    let mut comb = [1u32, 2, 3];
    let a = &mut comb[0];
    let b = &mut comb[1];
    *a += 1;
    *b += 1;
}

fn added_to_while_lent_out() {
    let mut song = String::from("hum");
    let singer = &mut song;
    song += "m";
    singer.push('!');
}

fn added_to_while_read() {
    let mut song = String::from("hum");
    let listener = &song;
    song += "m";
    println!("{}", listener);
}

fn pushed_to_while_read() {
    let mut song = String::from("hum");
    let listener = &song;
    song.push('m');
    println!("{}", listener);
}

fn measured_while_lent_out() {
    let mut song = "hum".to_string();
    let singer = &mut song;
    let n = song.len();
    singer.push('!');
    println!("{}", n);
}

fn printed_while_lent_out() {
    let mut song = String::from("hum");
    let singer = &mut song;
    println!("{}", song);
    singer.push('!');
}

fn compared_while_lent_out() {
    let mut song = String::from("hum");
    let other = String::from("buzz");
    let singer = &mut song;
    if song == other {
        println!("the same");
    }
    singer.push('!');
}

fn through_a_reference_that_was_handed_in(hive: &mut Vec<u32>) {
    let first = &hive[0];
    hive.push(1);
    println!("{}", first);
}

fn all_replaced_through_a_reference(hive: &mut Vec<u32>) {
    let first = &hive[0];
    *hive = vec![];
    println!("{}", first);
}

fn pushed_to_while_gone_over() {
    let mut hive = vec![1u32, 2];
    for bee in &hive {
        hive.push(*bee);
    }
}

fn emptied_while_gone_over_to_write() {
    let mut hive = vec![1u32, 2];
    for bee in &mut hive {
        hive.clear();
        *bee += 1;
    }
}

// allowed: what is in the brackets is worked out before the vector is lent
// to `push`
fn its_own_length_pushed() {
    let mut hive = vec![10usize];
    hive.push(hive.len());
    hive.push(hive[0]);
    let n = hive.len();
    hive[n - 1] = 5;
    println!("{:?}", hive);
}

// allowed: each loan is over before the next is made
fn one_after_another() {
    let mut hive = vec![10u32, 20];
    let first = &mut hive[0];
    *first += 1;
    let second = &mut hive[1];
    *second += 1;
    for bee in &hive {
        println!("{}", bee);
    }
    hive.push(30);
}

fn main() {
    an_element_kept_while_more_is_pushed();
    pushed_through_one_name_while_lent_to_another();
    the_index_reads_what_the_assignment_writes();
    the_length_read_while_an_element_is_lent_out();
    two_elements_of_a_vector_lent_out();
    two_elements_of_an_array_lent_out();
    added_to_while_lent_out();
    added_to_while_read();
    pushed_to_while_read();
    measured_while_lent_out();
    printed_while_lent_out();
    compared_while_lent_out();
    let mut hive = vec![1u32];
    through_a_reference_that_was_handed_in(&mut hive);
    all_replaced_through_a_reference(&mut hive);
    pushed_to_while_gone_over();
    emptied_while_gone_over_to_write();
    its_own_length_pushed();
    one_after_another();
}
