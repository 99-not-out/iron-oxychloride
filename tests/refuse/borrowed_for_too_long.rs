// A loan that would outlast what is lent: a variable goes at the end of its
// block and a reference to it is used after that, a function hands back a
// reference to something of its own, a value in no variable is gone at the
// end of the statement that made it. Each function is a case of its own.

struct Tag<'a> {
    weight: &'a u32,
}

fn kept_past_the_block() {
    let outside;
    {
        let inside = 5u32;
        outside = &inside;
    }
    println!("{}", outside);
}

fn an_element_kept_past_the_block() {
    let first;
    {
        let crate_ = vec![4u32, 5];
        first = crate_.first();
    }
    println!("{:?}", first);
}

fn pushed_onto_a_list_that_stays() {
    let mut kept: Vec<&String> = Vec::new();
    {
        let label = String::from("wool");
        kept.push(&label);
    }
    println!("{:?}", kept);
}

fn pushed_at_each_turn() {
    let mut kept: Vec<&String> = Vec::new();
    for n in 0..2 {
        let label = n.to_string();
        kept.push(&label);
    }
    println!("{}", kept.len());
}

fn kept_past_a_loop_that_is_left() {
    let last;
    loop {
        let bale = 5u32;
        last = &bale;
        break;
    }
    println!("{}", last);
}

fn an_iterator_kept_past_the_block() {
    let heavier;
    {
        let bales = vec![4u32, 5];
        heavier = bales.iter().map(|bale| bale + 1);
    }
    for bale in heavier {
        println!("{}", bale);
    }
}

fn a_view_of_an_element_kept_past_the_block() {
    let first;
    {
        let labels = vec![String::from("wool")];
        first = labels[0].as_str();
    }
    println!("{}", first);
}

fn kept_in_a_struct_past_the_block() {
    let tag;
    {
        let weight = 7u32;
        tag = Tag { weight: &weight };
    }
    println!("{}", tag.weight);
}

fn handed_from_one_name_to_another_past_the_block() {
    let outside;
    {
        let inside = 5u32;
        let near = &inside;
        outside = near;
    }
    println!("{}", outside);
}

fn what_a_box_holds_kept_past_the_block() {
    let outside: &u32;
    {
        let tin = Box::new(5u32);
        outside = &*tin;
    }
    println!("{}", outside);
}

fn taken_out_of_a_box_that_goes() {
    let outside: &u32;
    {
        let inside = 5u32;
        let tin = Box::new(&inside);
        outside = *tin;
    }
    println!("{}", outside);
}

fn the_value_of_a_block() {
    let outside = {
        let inside = 5u32;
        &inside
    };
    println!("{}", outside);
}

fn a_reference_to_its_own<'a>() -> &'a String {
    let label = String::new();
    &label
}

fn a_view_of_its_own<'a>() -> &'a str {
    let label = String::from("wool");
    label.as_str()
}

fn a_reference_to_what_it_was_given<'a>(label: String) -> &'a String {
    &label
}

fn a_slice_of_its_own<'a>() -> &'a [u32] {
    let bales = vec![4u32];
    &bales[..]
}

fn the_first_of_its_own<'a>() -> Option<&'a u32> {
    let bales = vec![4u32];
    bales.first()
}

fn a_part_of_its_own<'a>() -> &'a u32 {
    let pair = (1u32, 2u32);
    &pair.0
}

fn what_its_own_box_holds<'a>() -> &'a u32 {
    let tin = Box::new(1u32);
    &*tin
}

fn an_element_of_a_copy<'a>(bales: &'a Vec<u32>) -> &'a u32 {
    let copy = bales.clone();
    &copy[0]
}

fn returned_early<'a>(heavy: bool) -> &'a u32 {
    let bale = 5u32;
    if heavy {
        return &bale;
    }
    &7
}

fn through_another_name<'a>() -> &'a u32 {
    let bale = 5u32;
    let near = &bale;
    let nearer = near;
    nearer
}

fn trimmed_from_its_own<'a>() -> &'a str {
    let label = String::from(" wool ");
    let trimmed = label.trim();
    trimmed
}

fn in_a_pair<'a>() -> (&'a u32, u32) {
    let bale = 1u32;
    (&bale, 2)
}

fn in_a_struct<'a>() -> Tag<'a> {
    let weight = 1u32;
    Tag { weight: &weight }
}

fn a_number_it_was_given<'a>(weight: u32) -> &'a u32 {
    &weight
}

fn an_element_of_its_own_array<'a>() -> &'a u32 {
    let row = [1u32, 2];
    &row[0]
}

fn a_slice_of_what_it_was_given<'a>(bales: Vec<u32>) -> &'a [u32] {
    bales.as_slice()
}

fn from_one_arm<'a>(heavy: bool) -> &'a u32 {
    let bale = 5u32;
    if heavy {
        &bale
    } else {
        &7
    }
}

fn a_view_of_what_is_in_no_variable() {
    let label: &str = String::from("gone").as_str();
    println!("{}", label);
}

fn main() {
    kept_past_the_block();
    an_element_kept_past_the_block();
    pushed_onto_a_list_that_stays();
    pushed_at_each_turn();
    kept_past_a_loop_that_is_left();
    an_iterator_kept_past_the_block();
    a_view_of_an_element_kept_past_the_block();
    kept_in_a_struct_past_the_block();
    handed_from_one_name_to_another_past_the_block();
    what_a_box_holds_kept_past_the_block();
    taken_out_of_a_box_that_goes();
    the_value_of_a_block();
    a_reference_to_its_own();
    a_view_of_its_own();
    a_reference_to_what_it_was_given(String::new());
    a_slice_of_its_own();
    the_first_of_its_own();
    a_part_of_its_own();
    what_its_own_box_holds();
    an_element_of_a_copy(&vec![1]);
    returned_early(true);
    through_another_name();
    trimmed_from_its_own();
    in_a_pair();
    in_a_struct();
    a_number_it_was_given(1);
    an_element_of_its_own_array();
    a_slice_of_what_it_was_given(vec![1]);
    from_one_arm(true);
    a_view_of_what_is_in_no_variable();
}
