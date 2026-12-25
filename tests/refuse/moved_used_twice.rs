// A value that has gone is used in more than one place. rustc reports one
// of the uses: the first that it comes to, and it does not come to them in
// the order they are written in. It goes over an `else` before its `then`,
// and over what follows a `while` or a `for` before the body of the loop.
// Every function here is refused once; moved_used_twice.expected says where.

fn bake(loaf: String) -> usize {
    loaf.len()
}

fn weigh(loaf: &String) -> usize {
    loaf.len()
}

fn oven_hot() -> bool {
    true
}

fn loaf() -> String {
    String::from("rye")
}

enum Tray {
    Rolls(String),
    Buns(String),
    Bare,
}

// branches

fn in_both_branches() {
    let l = loaf();
    bake(l);
    if oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_a_not() {
    let l = loaf();
    bake(l);
    if !oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_an_and() {
    let l = loaf();
    bake(l);
    if oven_hot() && oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_an_or() {
    let l = loaf();
    bake(l);
    if oven_hot() || oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_a_not_and() {
    let l = loaf();
    bake(l);
    if !(oven_hot() && oven_hot()) {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

// (a `!` on one side of an `&&` or an `||` turns that side's two ways on
// round, and with them which branch is come to first)

fn in_both_branches_of_a_not_one_and_the_other() {
    let l = loaf();
    bake(l);
    if !oven_hot() && oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_one_and_not_the_other() {
    let l = loaf();
    bake(l);
    if oven_hot() && !oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_a_not_one_or_the_other() {
    let l = loaf();
    bake(l);
    if !oven_hot() || oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_one_or_not_the_other() {
    let l = loaf();
    bake(l);
    if oven_hot() || !oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_a_not_either() {
    let l = loaf();
    bake(l);
    if !(oven_hot() || oven_hot()) {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_every_branch_of_a_chain() {
    let l = loaf();
    bake(l);
    if oven_hot() {
        weigh(&l);
    } else if oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_a_branch_and_after_it() {
    let l = loaf();
    bake(l);
    if oven_hot() {
        weigh(&l);
    }
    weigh(&l);
}

fn in_the_condition_and_the_branches() {
    let l = loaf();
    bake(l);
    if l.is_empty() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_both_branches_of_an_if_let() {
    let l = loaf();
    let shelf = Some(3);
    bake(l);
    if let Some(_) = shelf {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

fn in_every_arm() {
    let l = loaf();
    bake(l);
    match 3 {
        1 => weigh(&l),
        2 => weigh(&l),
        _ => weigh(&l),
    };
}

fn a_part_in_every_arm() {
    let tray = Tray::Rolls(loaf());
    drop(tray);
    match tray {
        Tray::Bare => {}
        Tray::Buns(b) => {
            bake(b);
        }
        Tray::Rolls(r) => {
            bake(r);
        }
    }
}

fn in_a_guard_and_an_arm() {
    let l = loaf();
    bake(l);
    match 3 {
        n if l.len() == n => n,
        _ => weigh(&l),
    };
}

fn never_set_in_both_branches() {
    let l: String;
    if oven_hot() {
        weigh(&l);
    } else {
        weigh(&l);
    }
}

// loops

fn in_a_while_and_after_it() {
    let l = loaf();
    bake(l);
    while oven_hot() {
        weigh(&l);
    }
    weigh(&l);
}

fn in_a_for_and_after_it() {
    let l = loaf();
    bake(l);
    for _ in 0..2 {
        weigh(&l);
    }
    weigh(&l);
}

fn in_a_loop_and_after_it() {
    let l = loaf();
    bake(l);
    loop {
        weigh(&l);
        if oven_hot() {
            break;
        }
    }
    weigh(&l);
}

// (a loop with no way out of it: what follows is never come to, and it is the
// loop that is refused)
fn in_a_loop_without_end_and_after_it() {
    let batch = (loaf(), loaf());
    loop {
        drop(batch);
    }
    weigh(&batch.0);
}

fn in_a_while_let_and_after_it() {
    let l = loaf();
    let mut shelf = Some(3);
    bake(l);
    while let Some(_) = shelf {
        weigh(&l);
        shelf = None;
    }
    weigh(&l);
}

fn gone_in_a_for_and_used_after_it() {
    let l = loaf();
    for _ in 0..2 {
        bake(l);
    }
    weigh(&l);
}

fn gone_in_a_while_and_used_after_it() {
    let l = loaf();
    while oven_hot() {
        bake(l);
    }
    weigh(&l);
}

fn gone_on_one_turn_and_used_on_another() {
    let l = loaf();
    loop {
        if oven_hot() {
            bake(l);
        } else {
            weigh(&l);
        }
    }
}

fn in_the_condition_of_a_while_and_after_it() {
    let l = loaf();
    bake(l);
    while oven_hot() && l.is_empty() {
        bake(loaf());
    }
    weigh(&l);
}

fn in_a_while_inside_a_while() {
    let l = loaf();
    bake(l);
    while oven_hot() {
        while oven_hot() {
            weigh(&l);
        }
        bake(loaf());
    }
    weigh(&l);
}

fn in_a_for_inside_a_for() {
    let l = loaf();
    bake(l);
    for _ in 0..2 {
        for _ in 0..2 {
            weigh(&l);
        }
        weigh(&l);
    }
}

fn in_a_while_inside_a_branch() {
    let l = loaf();
    bake(l);
    if oven_hot() {
        while oven_hot() {
            weigh(&l);
        }
        weigh(&l);
    } else {
        weigh(&l);
    }
    weigh(&l);
}

fn in_a_while_inside_the_other_branch() {
    let l = loaf();
    bake(l);
    if oven_hot() {
        bake(loaf());
    } else {
        while oven_hot() {
            weigh(&l);
        }
        bake(loaf());
    }
    weigh(&l);
}

fn in_a_while_inside_an_arm() {
    let l = loaf();
    bake(l);
    match 3 {
        1 => {
            while oven_hot() {
                weigh(&l);
            }
        }
        _ => {
            weigh(&l);
        }
    }
    weigh(&l);
}

// leaving early

fn after_a_break() {
    let l = loaf();
    bake(l);
    loop {
        if oven_hot() {
            break;
        }
        weigh(&l);
    }
    weigh(&l);
}

fn before_a_break() {
    let l = loaf();
    bake(l);
    loop {
        if oven_hot() {
            weigh(&l);
            break;
        }
    }
    weigh(&l);
}

fn after_a_break_out_of_two_loops() {
    let l = loaf();
    bake(l);
    'ovens: loop {
        loop {
            if oven_hot() {
                break 'ovens;
            }
            weigh(&l);
        }
    }
    weigh(&l);
}

fn after_a_continue() {
    let l = loaf();
    bake(l);
    for _ in 0..2 {
        if oven_hot() {
            continue;
        }
        weigh(&l);
    }
    weigh(&l);
}

fn after_a_return_from_a_for() {
    let l = loaf();
    bake(l);
    for _ in 0..2 {
        if oven_hot() {
            return;
        }
        weigh(&l);
    }
    weigh(&l);
}

fn in_a_block_that_can_be_left() {
    let l = loaf();
    bake(l);
    let count = 'tally: {
        if oven_hot() {
            break 'tally 1;
        }
        weigh(&l);
        2
    };
    weigh(&l);
    bake(count.to_string());
}

fn where_a_let_does_not_match() {
    let l = loaf();
    let shelf = Some(3);
    bake(l);
    let Some(_n) = shelf else {
        weigh(&l);
        return;
    };
    weigh(&l);
}

fn after_a_question_mark() -> Option<usize> {
    let l = loaf();
    let shelf = Some(3);
    bake(l);
    let n = shelf?;
    weigh(&l);
    Some(n + weigh(&l))
}

// parts of what went

fn two_parts_one_after_the_other() {
    let pair = (loaf(), loaf());
    drop(pair);
    weigh(&pair.0);
    weigh(&pair.1);
}

fn two_parts_in_two_branches() {
    let pair = (loaf(), loaf());
    drop(pair);
    if oven_hot() {
        weigh(&pair.0);
    } else {
        weigh(&pair.1);
    }
}

fn a_part_and_then_the_whole() {
    let pair = (loaf(), loaf());
    drop(pair);
    weigh(&pair.0);
    drop(pair);
}

// a closure is gone over as a function of its own

fn in_both_branches_inside_a_closure() {
    let l = loaf();
    let later = move || {
        bake(l);
        if oven_hot() {
            weigh(&l);
        } else {
            weigh(&l);
        }
    };
    later();
}

fn main() {
    in_both_branches();
    in_both_branches_of_a_not();
    in_both_branches_of_an_and();
    in_both_branches_of_an_or();
    in_both_branches_of_a_not_and();
    in_both_branches_of_a_not_one_and_the_other();
    in_both_branches_of_one_and_not_the_other();
    in_both_branches_of_a_not_one_or_the_other();
    in_both_branches_of_one_or_not_the_other();
    in_both_branches_of_a_not_either();
    in_every_branch_of_a_chain();
    in_a_branch_and_after_it();
    in_the_condition_and_the_branches();
    in_both_branches_of_an_if_let();
    in_every_arm();
    a_part_in_every_arm();
    in_a_guard_and_an_arm();
    never_set_in_both_branches();
    in_a_while_and_after_it();
    in_a_for_and_after_it();
    in_a_loop_and_after_it();
    in_a_loop_without_end_and_after_it();
    in_a_while_let_and_after_it();
    gone_in_a_for_and_used_after_it();
    gone_in_a_while_and_used_after_it();
    gone_on_one_turn_and_used_on_another();
    in_the_condition_of_a_while_and_after_it();
    in_a_while_inside_a_while();
    in_a_for_inside_a_for();
    in_a_while_inside_a_branch();
    in_a_while_inside_the_other_branch();
    in_a_while_inside_an_arm();
    after_a_break();
    before_a_break();
    after_a_break_out_of_two_loops();
    after_a_continue();
    after_a_return_from_a_for();
    in_a_block_that_can_be_left();
    where_a_let_does_not_match();
    after_a_question_mark();
    two_parts_one_after_the_other();
    two_parts_in_two_branches();
    a_part_and_then_the_whole();
    in_both_branches_inside_a_closure();
}
