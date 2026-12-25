// Closures and moves. A closure that gives away something it took can be
// called once, and calling it uses it up; a closure that took something by
// value is moved like any other value that owns something. And where an `Fn`
// or an `FnMut` is wanted -- one that can be called again -- what the closure
// took has to stay in it: giving it away in there is E0507.
// moved_closures.expected says where rustc refuses each of these, and with
// what words.

struct Forme {
    title: String,
    lines: Vec<String>,
    copies: u32,
}

struct Job {
    run: Box<dyn FnOnce() -> usize>,
}

fn paper() -> String {
    String::from("laid")
}

fn forme() -> Forme {
    Forme { title: paper(), lines: vec![paper()], copies: 2 }
}

fn bind(sheet: String) -> usize {
    sheet.len()
}

fn proof(sheet: &String) -> usize {
    sheet.len()
}

fn read(forme: &Forme) -> usize {
    forme.lines.len() + forme.copies as usize
}

fn rush() -> bool {
    true
}

fn once<F: FnOnce() -> usize>(f: F) -> usize {
    f()
}

fn each_time<F: Fn() -> usize>(f: F) -> usize {
    f() + f()
}

fn counting<F: FnMut() -> usize>(mut f: F) -> usize {
    f() + f()
}

// a closure that gives away what it took can be called once

fn called_twice() {
    let sheet = paper();
    let print = move || bind(sheet);
    print();
    print();
}

fn called_twice_though_not_said_to_move() {
    let sheet = paper();
    let print = || bind(sheet);
    print();
    print();
}

fn called_for_its_value_twice() {
    let sheet = paper();
    let print = || {
        let mine = sheet;
        mine.len()
    };
    let first = print();
    let second = print();
    println!("{}", first + second);
}

fn called_in_a_loop() {
    let sheet = paper();
    let print = move || bind(sheet);
    for _ in 0..2 {
        print();
    }
}

fn called_on_one_way_and_then_again() {
    let sheet = paper();
    let print = move || bind(sheet);
    if rush() {
        print();
    }
    print();
}

fn given_another_name_and_called_twice() {
    let sheet = paper();
    let print = move || bind(sheet);
    let again = print;
    again();
    again();
}

fn handed_over_twice() {
    let sheet = paper();
    let print = || bind(sheet);
    once(print);
    once(print);
}

fn given_away_twice() {
    let sheet = paper();
    let print = || bind(sheet);
    let first = print;
    let second = print;
    println!("{}", first() + second());
}

fn given_away_and_then_called() {
    let sheet = paper();
    let count = move || sheet.len();
    let other = count;
    count();
    other();
}

fn put_in_a_pair_and_then_called() {
    let sheet = paper();
    let print = move || bind(sheet);
    let pair = (print, 1);
    print();
}

fn called_twice_inside_another() {
    let sheet = paper();
    let outer = || {
        let inner = || bind(sheet);
        inner();
        inner()
    };
    outer();
}

fn taken_by_another_and_then_called() {
    let sheet = paper();
    let print = move || bind(sheet);
    let later = move || print();
    print();
    later();
}

// a closure that borrowed something to write to is the only one there is

fn one_that_counts_given_away_and_then_called() {
    let mut pulls = 0;
    let mut pull = || {
        pulls += 1;
        pulls
    };
    let other = pull;
    pull();
}

fn one_that_counts_handed_over_twice() {
    let mut pulls = 0;
    let pull = || {
        pulls += 1;
        pulls
    };
    counting(pull);
    counting(pull);
}

fn one_that_sets_given_away_and_then_called() {
    let mut title = paper();
    let mut retitle = || title = paper();
    let other = retitle;
    retitle();
}

fn one_that_adds_given_away_and_then_called() {
    let mut lines = vec![paper()];
    let mut add = || lines.push(paper());
    let other = add;
    add();
}

fn one_around_one_that_counts() {
    let mut pulls = 0;
    let mut outer = || {
        let mut inner = || pulls += 1;
        inner();
    };
    let other = outer;
    outer();
}

fn written_to_by_one_after_it_went() {
    let mut sheet = paper();
    bind(sheet);
    let mut again = || sheet = paper();
    again();
}

fn added_to_by_one_after_it_went() {
    let mut sheet = paper();
    bind(sheet);
    let mut longer = || sheet.push('s');
    longer();
}

// what is said to be an `FnOnce` is used up by being called

fn a_parameter_called_twice<F: FnOnce() -> usize>(f: F) -> usize {
    let first = f();
    first + f()
}

fn an_impl_called_twice(f: impl FnOnce() -> usize) -> usize {
    let first = f();
    first + f()
}

fn a_boxed_one_called_twice(f: Box<dyn FnOnce() -> usize>) -> usize {
    let first = f();
    first + f()
}

fn out_of_a_job_twice(job: Job) -> usize {
    let first = (job.run)();
    first + (job.run)()
}

fn out_of_an_option_twice(maybe: Option<Box<dyn FnOnce() -> usize>>) -> usize {
    if let Some(f) = maybe {
        let first = f();
        return first + f();
    }
    0
}

fn given_away_twice_whatever_it_is<F: Fn() -> usize>(f: F) -> usize {
    let kept = f;
    let again = f;
    kept() + again()
}

// what a closure took has gone from where it was

fn taken_by_one_said_to_move() {
    let sheet = paper();
    let count = move || sheet.len();
    proof(&sheet);
    count();
}

fn taken_by_one_that_gives_it_away() {
    let sheet = paper();
    let print = || bind(sheet);
    proof(&sheet);
    print();
}

fn a_part_taken() {
    let forme = forme();
    let print = || bind(forme.title);
    proof(&forme.title);
    print();
}

fn a_part_taken_and_the_whole_wanted() {
    let forme = forme();
    let print = || bind(forme.title);
    read(&forme);
    print();
}

fn taken_on_every_turn() {
    let sheet = paper();
    let mut jobs = Vec::new();
    for _ in 0..2 {
        jobs.push(|| bind(sheet));
    }
}

fn given_away_twice_inside() {
    let sheet = paper();
    let print = || {
        bind(sheet);
        bind(sheet)
    };
    print();
}

fn taken_and_then_given_away() {
    let sheet = paper();
    let look = move || proof(&sheet);
    bind(sheet);
    look();
}

// where an `Fn` or an `FnMut` is wanted, what the closure took stays in it

fn given_away_by_an_fn() {
    let sheet = paper();
    each_time(|| bind(sheet));
}

fn given_away_by_an_fn_mut() {
    let sheet = paper();
    counting(|| bind(sheet));
}

fn given_away_by_an_fn_said_to_move() {
    let sheet = paper();
    each_time(move || bind(sheet));
}

fn a_part_given_away_by_an_fn() {
    let forme = forme();
    each_time(|| bind(forme.title));
}

fn a_part_given_away_where_the_whole_was_taken() {
    let forme = forme();
    each_time(|| {
        let lines = read(&forme);
        lines + bind(forme.title)
    });
}

fn out_of_a_box_by_an_fn() {
    let boxed = Box::new(paper());
    each_time(|| bind(*boxed));
}

fn taken_by_a_closure_inside_an_fn() {
    let sheet = paper();
    each_time(|| {
        let inner = move || bind(sheet);
        inner()
    });
}

fn given_a_name_inside_an_fn() {
    let sheet = paper();
    each_time(|| {
        let mine = sheet;
        mine.len()
    });
}

fn given_away_twice_by_an_fn() {
    let sheet = paper();
    each_time(|| {
        bind(sheet);
        bind(sheet)
    });
}

fn gone_afterwards_all_the_same() {
    let sheet = paper();
    each_time(|| bind(sheet));
    proof(&sheet);
}

fn returned_as_an_fn() -> impl Fn() -> usize {
    let sheet = paper();
    move || bind(sheet)
}

fn behind_a_reference_to_an_fn() {
    let sheet = paper();
    let print: &dyn Fn() -> usize = &|| bind(sheet);
    print();
}

fn boxed_as_an_fn() {
    let sheet = paper();
    let print: Box<dyn Fn() -> usize> = Box::new(move || bind(sheet));
    print();
}

fn by_each_of_an_iterator() {
    let sheet = paper();
    let lines = vec![paper(), paper()];
    lines.iter().for_each(|_line| {
        bind(sheet);
    });
}

fn by_the_key_of_a_sort() {
    let sheet = paper();
    let mut sizes = vec![3, 1, 2];
    sizes.sort_by_key(|size| {
        bind(sheet);
        *size
    });
}

fn by_what_a_vec_keeps() {
    let sheet = paper();
    let mut sizes = vec![3, 1, 2];
    sizes.retain(|_size| {
        let mine = sheet;
        mine.is_empty()
    });
}

fn by_what_a_fold_adds_up() -> usize {
    let sheet = paper();
    let lines = vec![paper(), paper()];
    lines.iter().fold(0, |sum, line| sum + line.len() + bind(sheet))
}

fn by_what_a_map_makes_of_each() -> Vec<usize> {
    let sheet = paper();
    let lines = vec![paper(), paper()];
    lines.iter().map(|line| line.len() + bind(sheet)).collect()
}

fn taken_by_a_closure_inside_an_fn_and_wanted_after() {
    let sheet = paper();
    each_time(|| {
        let inner = move || bind(sheet);
        inner()
    });
    proof(&sheet);
}

// a closure that was lent something to write to is the only one of its kind

fn lent_a_count_to_write_to() {
    let mut pulls = 0;
    let mut pull = || {
        let count = &mut pulls;
        *count += 1;
    };
    let mut again = pull;
    pull();
    again();
}

// what had gone before the closure was made

fn made_of_what_went() {
    let forme = forme();
    let sold = forme;
    let count = || {
        proof(&forme.title);
        read(&forme)
    };
    count();
    read(&sold);
}

fn a_name_of_its_own_for_what_went() {
    let sheet = paper();
    bind(sheet);
    let print = |sheet: String| bind(sheet);
    print(paper());
    proof(&sheet);
}

fn taken_apart_as_it_is_handed_in() {
    let pair = (paper(), paper());
    let first = pair;
    let print = |(left, right): (String, String)| bind(left) + bind(right);
    print(pair);
    proof(&first.0);
}

fn a_loop_inside_one_made_on_every_turn() {
    let sheet = paper();
    for _ in 0..2 {
        let print = || {
            loop {
                if rush() {
                    break;
                }
                bind(sheet);
            }
        };
        print();
    }
}

// a value whose type has a `drop` of its own is taken whole

struct Press {
    plate: String,
    pulls: u32,
}

impl Drop for Press {
    fn drop(&mut self) {}
}

struct Shop {
    press: Press,
    sign: String,
}

fn press() -> Press {
    Press { plate: paper(), pulls: 0 }
}

fn out_of_a_press_by_one_that_then_has_it() {
    let press = press();
    let strip = || bind(press.plate);
    strip();
    println!("{}", press.pulls);
}

fn a_press_taken_for_its_plate() {
    let press = press();
    let peek = move || proof(&press.plate);
    println!("{}", press.pulls);
    peek();
}

fn a_shop_whose_press_was_taken(shop: Shop) {
    let peek = move || proof(&shop.press.plate);
    proof(&shop.sign);
    let whole = shop;
    peek();
}

fn main() {
    called_twice();
    called_twice_though_not_said_to_move();
    called_for_its_value_twice();
    called_in_a_loop();
    called_on_one_way_and_then_again();
    given_another_name_and_called_twice();
    handed_over_twice();
    given_away_twice();
    given_away_and_then_called();
    put_in_a_pair_and_then_called();
    called_twice_inside_another();
    taken_by_another_and_then_called();
    one_that_counts_given_away_and_then_called();
    one_that_counts_handed_over_twice();
    one_that_sets_given_away_and_then_called();
    one_that_adds_given_away_and_then_called();
    one_around_one_that_counts();
    written_to_by_one_after_it_went();
    added_to_by_one_after_it_went();
    a_parameter_called_twice(|| 1);
    an_impl_called_twice(|| 2);
    a_boxed_one_called_twice(Box::new(|| 3));
    out_of_a_job_twice(Job { run: Box::new(|| 4) });
    out_of_an_option_twice(None);
    given_away_twice_whatever_it_is(|| 5);
    taken_by_one_said_to_move();
    taken_by_one_that_gives_it_away();
    a_part_taken();
    a_part_taken_and_the_whole_wanted();
    taken_on_every_turn();
    given_away_twice_inside();
    taken_and_then_given_away();
    given_away_by_an_fn();
    given_away_by_an_fn_mut();
    given_away_by_an_fn_said_to_move();
    a_part_given_away_by_an_fn();
    a_part_given_away_where_the_whole_was_taken();
    out_of_a_box_by_an_fn();
    taken_by_a_closure_inside_an_fn();
    given_a_name_inside_an_fn();
    given_away_twice_by_an_fn();
    gone_afterwards_all_the_same();
    returned_as_an_fn()();
    behind_a_reference_to_an_fn();
    boxed_as_an_fn();
    by_each_of_an_iterator();
    by_the_key_of_a_sort();
    by_what_a_vec_keeps();
    by_what_a_fold_adds_up();
    by_what_a_map_makes_of_each();
    taken_by_a_closure_inside_an_fn_and_wanted_after();
    lent_a_count_to_write_to();
    made_of_what_went();
    a_name_of_its_own_for_what_went();
    taken_apart_as_it_is_handed_in();
    a_loop_inside_one_made_on_every_turn();
    out_of_a_press_by_one_that_then_has_it();
    a_press_taken_for_its_plate();
    a_shop_whose_press_was_taken(Shop { press: press(), sign: paper() });
}
