// Where rustc points when a value is used after it has gone, and what it
// calls that value. Every function here is refused once; moved_where.expected
// has rustc's error for each, with the line and the column it is at.

struct Bolt {
    dye: String,
    yards: u32,
    ends: (String, String),
    tag: Box<u32>,
}

struct Label(String);

struct Swatch {
    warp: u32,
    weft: u32,
    note: String,
}

fn bolt() -> Bolt {
    Bolt {
        dye: String::from("madder"),
        yards: 12,
        ends: (String::from("selvedge"), String::from("fringe")),
        tag: Box::new(7),
    }
}

fn swatch() -> Swatch {
    Swatch { warp: 2, weft: 3, note: String::from("twill") }
}

fn word() -> String {
    String::from("heddle")
}

// where the values go
fn sold<T>(_: T) {}

fn shelved<T>(_: Box<T>) {}

// An expression that starts with the value is pointed at where it starts.

fn a_field_twice() {
    let b = bolt();
    sold(b.dye);
    let again = b.dye;
}

fn a_method_that_borrows() {
    let w = word();
    sold(w);
    let n = w.len();
}

fn a_method_that_takes() {
    let w = word();
    sold(w);
    let bytes = w.into_bytes();
}

fn cloned() {
    let w = word();
    sold(w);
    let copy = w.clone();
}

fn added() {
    let w = word();
    sold(w);
    let longer = w + "s";
}

fn compared() {
    let w = word();
    sold(w);
    if w == "reed" {
        sold(1);
    }
}

fn inside_brackets() {
    let w = word();
    sold(w);
    let n = (w).len();
}

// The value is called by as much of its name as was ever moved or written.

fn a_number_of_the_whole() {
    let b = bolt();
    sold(b);
    let y = b.yards;
}

fn a_field_taken_of_the_whole() {
    let b = bolt();
    sold(b);
    let bytes = b.dye.into_bytes();
}

fn named_by_a_later_move() {
    let b = bolt();
    sold(b);
    println!("{}", b.dye);
    let dye = b.dye;
}

fn the_rest_of_a_pair() {
    let b = bolt();
    sold(b.ends.0);
    let ends = b.ends;
}

fn a_part_of_what_went() {
    let b = bolt();
    sold(b.ends);
    let n = b.ends.1.len();
}

fn through_a_tuple_struct() {
    let label = Label(word());
    sold(label);
    let n = label.0.len();
}

fn the_part_of_a_tuple_struct_that_went() {
    let label = Label(word());
    sold(label.0);
    let n = label.0.len();
}

// A reference is pointed at where its `&` is, and a closure where it starts.

fn a_reference() {
    let w = word();
    sold(w);
    let r = &w;
}

fn a_reference_passed_on() {
    let w = word();
    sold(w);
    sold(&w);
}

fn a_reference_to_a_field() {
    let b = bolt();
    sold(b);
    let dye = &b.dye;
}

fn a_reference_to_a_part_of_a_part() {
    let b = bolt();
    sold(b);
    let first = &b.ends.0;
}

fn a_closure_that_borrows() {
    let w = word();
    sold(w);
    let length = || w.len();
}

fn a_closure_that_takes() {
    let w = word();
    sold(w);
    let later = || sold(w);
}

fn a_move_closure() {
    let w = word();
    sold(w);
    let length = move || w.len();
}

fn a_closure_inside_a_closure() {
    let w = word();
    sold(w);
    let outer = || {
        let inner = || w.len();
        inner()
    };
}

// What a value is put into, or handed to.

fn inside_a_struct() {
    let w = word();
    sold(w);
    let s = Swatch { warp: 1, weft: 1, note: w };
}

fn inside_a_tuple_struct() {
    let w = word();
    sold(w);
    let label = Label(w);
}

fn inside_a_tuple() {
    let w = word();
    sold(w);
    let pair = (1, w);
}

fn inside_an_array() {
    let w = word();
    sold(w);
    let one = [w];
}

fn inside_a_vec() {
    let w = word();
    sold(w);
    let all = vec![w];
}

fn inside_an_option() {
    let w = word();
    sold(w);
    let maybe = Some(w);
}

fn inside_a_block() {
    let w = word();
    sold(w);
    let same = { w };
}

fn returned() -> String {
    let w = word();
    sold(w);
    return w;
}

fn assigned() {
    let w = word();
    let mut other = word();
    sold(w);
    other = w;
}

fn the_rest_given() {
    let s = swatch();
    sold(s.note);
    let wider = Swatch { warp: 9, ..s };
}

fn the_rest_copied() {
    let s = swatch();
    sold(s);
    let wider = Swatch { warp: 9, note: word(), ..s };
}

// Loops and elements.

fn a_for_loop() {
    let threads = vec![3, 5];
    sold(threads);
    for t in threads {
        sold(t);
    }
}

fn a_for_loop_over_a_reference() {
    let threads = vec![word()];
    sold(threads);
    for t in &threads {
        sold(t.len());
    }
}

fn a_for_loop_over_iter() {
    let threads = vec![word()];
    sold(threads);
    for t in threads.iter() {
        sold(t.len());
    }
}

fn an_element() {
    let counts = vec![4, 9];
    sold(counts);
    let first = counts[0];
}

fn an_element_measured() {
    let words = vec![word()];
    sold(words);
    let n = words[0].len();
}

fn an_array_element_measured() {
    let words = [word()];
    sold(words);
    let n = words[0].len();
}

// Writing to a part of what has gone, or through it.

fn a_number_added_to() {
    let mut b = bolt();
    sold(b);
    b.yards += 1;
}

fn a_tuple_number_added_to() {
    let mut count = (1, word());
    sold(count);
    count.0 += 2;
}

fn a_string_added_to() {
    let mut w = word();
    sold(w);
    w += "s";
}

fn a_vec_element_written() {
    let mut counts = vec![4];
    sold(counts);
    counts[0] = 2;
}

fn a_vec_element_added_to() {
    let mut counts = vec![4];
    sold(counts);
    counts[0] += 2;
}

fn an_array_element_written() {
    let mut words = [word()];
    sold(words);
    words[0] = word();
}

fn a_field_written_of_the_whole() {
    let mut b = bolt();
    sold(b);
    b.ends.0 = word();
}

fn written_through_a_box() {
    let mut boxed = Box::new(5);
    shelved(boxed);
    *boxed = 6;
}

fn read_through_a_box() {
    let boxed = Box::new(5);
    shelved(boxed);
    let n = *boxed;
}

fn a_method_through_a_box() {
    let boxed = Box::new(vec![1]);
    shelved(boxed);
    let n = boxed.len();
}

fn written_through_a_boxed_field() {
    let mut b = bolt();
    sold(b);
    *b.tag = 4;
}

fn a_field_written_through_a_box() {
    let mut boxed = Box::new(swatch());
    shelved(boxed);
    boxed.warp = 3;
}

fn a_field_written_of_what_a_box_held() {
    let mut boxed = Box::new(swatch());
    sold(*boxed);
    boxed.warp = 3;
}

// A variable that a format string names is pointed at inside the string.

fn named_in_the_string() {
    let name = word();
    sold(name);
    println!("{name}");
}

fn named_with_a_width() {
    let name = word();
    sold(name);
    println!("{name:>9}");
}

fn named_after_escapes() {
    let name = word();
    sold(name);
    println!("\t{{}} \u{2713}\x41 {name}");
}

fn named_in_a_raw_string() {
    let name = word();
    sold(name);
    println!(r#"the "{name}""#);
}

fn named_on_a_later_line() {
    let name = word();
    sold(name);
    println!("warp
        and {name}");
}

fn named_after_a_line_that_goes_on() {
    let name = word();
    sold(name);
    println!("weft \
              and {name}");
}

fn named_twice() {
    let name = word();
    sold(name);
    println!("{name} {name}");
}

fn numbered() {
    let name = word();
    sold(name);
    println!("{0} {0}", name);
}

fn a_width_never_set() {
    let width: usize;
    println!("{:width$}", 1);
}

fn an_argument_measured() {
    let name = word();
    sold(name);
    println!("{}", name.len());
}

fn formatted() {
    let name = word();
    sold(name);
    let shout = format!("{name}!");
}

fn asserted_equal() {
    let name = word();
    sold(name);
    assert_eq!(name, "heddle");
}

fn asserted() {
    let name = word();
    sold(name);
    assert!(name.is_empty(), "odd {}", name);
}

fn main() {
    a_field_twice();
    a_method_that_borrows();
    a_method_that_takes();
    cloned();
    added();
    compared();
    inside_brackets();
    a_number_of_the_whole();
    a_field_taken_of_the_whole();
    named_by_a_later_move();
    the_rest_of_a_pair();
    a_part_of_what_went();
    through_a_tuple_struct();
    the_part_of_a_tuple_struct_that_went();
    a_reference();
    a_reference_passed_on();
    a_reference_to_a_field();
    a_reference_to_a_part_of_a_part();
    a_closure_that_borrows();
    a_closure_that_takes();
    a_move_closure();
    a_closure_inside_a_closure();
    inside_a_struct();
    inside_a_tuple_struct();
    inside_a_tuple();
    inside_an_array();
    inside_a_vec();
    inside_an_option();
    inside_a_block();
    sold(returned());
    assigned();
    the_rest_given();
    the_rest_copied();
    a_for_loop();
    a_for_loop_over_a_reference();
    a_for_loop_over_iter();
    an_element();
    an_element_measured();
    an_array_element_measured();
    a_number_added_to();
    a_tuple_number_added_to();
    a_string_added_to();
    a_vec_element_written();
    a_vec_element_added_to();
    an_array_element_written();
    a_field_written_of_the_whole();
    written_through_a_box();
    read_through_a_box();
    a_method_through_a_box();
    written_through_a_boxed_field();
    a_field_written_through_a_box();
    a_field_written_of_what_a_box_held();
    named_in_the_string();
    named_with_a_width();
    named_after_escapes();
    named_in_a_raw_string();
    named_on_a_later_line();
    named_after_a_line_that_goes_on();
    named_twice();
    numbered();
    a_width_never_set();
    an_argument_measured();
    formatted();
    asserted_equal();
    asserted();
}
