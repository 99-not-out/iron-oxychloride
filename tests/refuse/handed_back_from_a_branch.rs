// A function that hands back a reference to something of its own, from one
// of several ways through it: an arm of a match, a branch of an `if`, a
// `break` out of a loop. Which expression rustc says does the handing back
// depends on how the ways come together, and it says only one thing of each
// variable. Each function is a case of its own.

fn first_arm_and_what_was_given<'a>(ebb: bool, far: &'a u32) -> &'a u32 {
    let near = 5u32;
    match ebb {
        true => &near,
        false => far,
    }
}

fn first_arm_and_a_fixed_word<'a>(ebb: bool) -> &'a str {
    let berth = String::from("north quay");
    match ebb {
        true => &berth,
        false => "at sea",
    }
}

fn each_arm_in_braces<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    let high = 9u32;
    match ebb {
        true => { &low }
        false => { &high }
    }
}

fn after_an_arm_that_leaves<'a>(depth: Option<u32>) -> &'a u32 {
    match depth {
        None => return &0,
        Some(fathoms) => &fathoms,
    }
}

fn the_only_arm<'a>(depth: Option<u32>) -> &'a u32 {
    let sounded = 4u32;
    match depth {
        _ => &sounded,
    }
}

fn one_of_three_branches<'a>(ebb: bool, slack: bool) -> &'a u32 {
    let low = 2u32;
    let high = 9u32;
    if ebb { &low } else if slack { &high } else { &0 }
}

fn out_of_a_loop_two_ways<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    let high = 9u32;
    loop {
        if ebb {
            break &low;
        }
        break &high;
    }
}

fn what_was_given_and_then_its_own<'a>(ebb: bool, far: &'a u32) -> &'a u32 {
    let near = 5u32;
    match ebb {
        true => far,
        false => &near,
    }
}

fn two_views<'a>(ebb: bool, far: &'a String) -> &'a str {
    let near = String::from("north quay");
    match ebb {
        true => near.as_str(),
        false => far.as_str(),
    }
}

fn wrapped_in_each_arm<'a>(ebb: bool) -> Option<&'a u32> {
    let low = 2u32;
    let high = 9u32;
    match ebb {
        true => Some(&low),
        false => Some(&high),
    }
}

fn through_a_name_in_the_second_arm<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    let mark = &low;
    match ebb {
        true => &0,
        false => mark,
    }
}

fn to_be_written_to_from_arms<'a>(ebb: bool) -> &'a mut u32 {
    let mut low = 2u32;
    let mut high = 9u32;
    match ebb {
        true => &mut low,
        false => &mut high,
    }
}

fn to_be_written_to_from_branches<'a>(ebb: bool) -> &'a mut u32 {
    let mut low = 2u32;
    let mut high = 9u32;
    if ebb { &mut low } else { &mut high }
}

fn a_match_in_a_branch<'a>(ebb: bool, slack: bool) -> &'a u32 {
    let low = 2u32;
    let high = 9u32;
    if ebb {
        match slack {
            true => &low,
            false => &high,
        }
    } else {
        &0
    }
}

fn out_of_a_block_by_name<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    'tide: {
        if ebb {
            break 'tide &low;
        }
        let nothing = &0;
        nothing
    }
}

fn for_as_long_as_the_program(ebb: bool) -> &'static u32 {
    let low = 2u32;
    match ebb {
        true => &0,
        false => &low,
    }
}

fn what_was_given_and_then_braces<'a>(ebb: bool, far: &'a u32) -> &'a u32 {
    let near = 5u32;
    match ebb {
        true => far,
        false => { &near }
    }
}

fn left_from_an_arm<'a>(depth: Option<u32>) -> &'a u32 {
    match depth {
        Some(fathoms) => return &fathoms,
        None => &0,
    }
}

fn a_view_and_a_fixed_word<'a>(ebb: bool) -> &'a str {
    let berth = String::from("north quay");
    match ebb {
        true => berth.as_str(),
        false => "at sea",
    }
}

fn a_match_that_is_returned<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    return match ebb {
        true => &low,
        false => &0,
    };
}

fn a_branch_that_is_returned<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    return if ebb { &low } else { &0 };
}

fn in_brackets<'a>() -> &'a u32 {
    let low = 2u32;
    (&low)
}

fn what_an_arm_took_out<'a>(depth: Option<u32>) -> &'a u32 {
    match depth {
        Some(fathoms) => &fathoms,
        None => &0,
    }
}

fn left_early_with_its_own<'a>(ebb: bool) -> &'a u32 {
    if ebb {
        let low = 2u32;
        return &low;
    }
    &0
}

fn out_of_a_loop_one_way<'a>() -> &'a u32 {
    loop {
        let low = 2u32;
        break &low;
    }
}

fn the_value_of_an_inner_block<'a>() -> &'a u32 {
    let low = 2u32;
    { &low }
}

fn made_in_a_branch<'a>(ebb: bool) -> &'a u32 {
    if ebb {
        let low = 2u32;
        &low
    } else {
        &0
    }
}

fn a_view_of_what_is_in_no_variable<'a>() -> &'a str {
    String::from("north quay").as_str()
}

fn a_reference_to_what_is_in_no_variable<'a>() -> &'a String {
    &String::from("north quay")
}

fn kept_and_then_handed_back<'a>() -> &'a str {
    let berth: &str = &String::from("north quay");
    berth
}

fn early_and_at_the_end<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    if ebb {
        return &low;
    }
    &low
}

fn early_twice<'a>(ebb: bool, slack: bool) -> &'a u32 {
    let low = 2u32;
    if ebb {
        return &low;
    }
    if slack {
        return &low;
    }
    &0
}

fn the_same_from_both_branches<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    if ebb { &low } else { &low }
}

fn two_names_for_one<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    let first = &low;
    let second = &low;
    if ebb {
        return second;
    }
    first
}

fn a_pair_of_its_own<'a>() -> (&'a u32, &'a u32) {
    let low = 2u32;
    let mark = &low;
    let high = 9u32;
    (mark, &high)
}

fn both_halves_the_same<'a>() -> (&'a u32, &'a u32) {
    let low = 2u32;
    (&low, &low)
}

fn made_inside_and_handed_back_later<'a>() -> &'a u32 {
    let mark;
    {
        let low = 2u32;
        mark = &low;
    }
    mark
}

fn through_a_name_two_ways<'a>(ebb: bool) -> &'a u32 {
    let low = 2u32;
    let mark = &low;
    if ebb {
        return mark;
    }
    mark
}

fn what_goes_over_its_own(depths: Vec<u32>) -> impl Iterator<Item = u32> {
    depths.iter().map(|depth| depth + 1)
}

fn main() {
    let far = 7u32;
    let word = String::from("south quay");
    first_arm_and_what_was_given(true, &far);
    first_arm_and_a_fixed_word(true);
    each_arm_in_braces(true);
    after_an_arm_that_leaves(None);
    the_only_arm(None);
    one_of_three_branches(true, false);
    out_of_a_loop_two_ways(true);
    what_was_given_and_then_its_own(true, &far);
    two_views(true, &word);
    wrapped_in_each_arm(true);
    through_a_name_in_the_second_arm(true);
    to_be_written_to_from_arms(true);
    to_be_written_to_from_branches(true);
    a_match_in_a_branch(true, false);
    out_of_a_block_by_name(true);
    for_as_long_as_the_program(true);
    what_was_given_and_then_braces(true, &far);
    left_from_an_arm(None);
    a_view_and_a_fixed_word(true);
    a_match_that_is_returned(true);
    a_branch_that_is_returned(true);
    in_brackets();
    what_an_arm_took_out(None);
    left_early_with_its_own(true);
    out_of_a_loop_one_way();
    the_value_of_an_inner_block();
    made_in_a_branch(true);
    a_view_of_what_is_in_no_variable();
    a_reference_to_what_is_in_no_variable();
    kept_and_then_handed_back();
    early_and_at_the_end(true);
    early_twice(true, false);
    the_same_from_both_branches(true);
    two_names_for_one(true);
    a_pair_of_its_own();
    both_halves_the_same();
    made_inside_and_handed_back_later();
    through_a_name_two_ways(true);
    what_goes_over_its_own(vec![1]).count();
}
