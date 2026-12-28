// What a failed `assert!` says of its condition is the expression as rustc prints one that it
// has read, however the program wrote it: close together, far apart, over several lines, with
// a comment in it, or by a macro. A condition that is longer than a line is broken where
// rustc breaks it. What `dbg!` says is the tokens, spaced as they were written.

#[derive(Debug, Clone, PartialEq)]
struct Firing {
    cone: u8,
    hours: u32,
    shelf: (u8, u8),
}

fn peak(cone: u8) -> u32 {
    1000 + 20 * cone as u32
}

fn loaded(cone: u8, hours: u32) -> Firing {
    Firing { cone, hours, shelf: (1, 2) }
}

fn hotter_than(firing: &Firing, degrees: u32, margin: u32) -> bool {
    peak(firing.cone) > degrees + margin
}

macro_rules! holds {
    ($condition:expr) => {
        assert!($condition)
    };
}

macro_rules! doubled_is {
    ($left:expr, $right:expr) => {
        assert!($left*2==$right)
    };
}

macro_rules! not_so {
    ($condition:expr) => {
        assert!(!$condition)
    };
}

macro_rules! below_zero {
    ($value:expr) => {
        assert!(-$value>0)
    };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn written_close_together() {
        let (bisque, glaze) = (6u8, 10u8);
        assert!(bisque==glaze);
    }

    #[test]
    fn written_far_apart() {
        let hours = 12;
        assert!( hours   <   loaded( 6 , 9 ) . hours );
    }

    #[test]
    fn written_over_lines_with_a_comment() {
        let (low, high) = (1240, 1180);
        assert!(
            low < high // the kiln has to climb
                && high < 1300
        );
    }

    #[test]
    fn with_a_comma_after_it() {
        let cones = vec![6, 10];
        assert!(cones.len()>2 /* a third is due */ ||cones.is_empty(), );
    }

    #[test]
    fn with_words_of_its_own() {
        let shelves = 3;
        assert!(shelves>5, "only {} shelves are loaded", shelves);
    }

    #[test]
    fn checked_in_a_debug_build() {
        let hours = 9;
        debug_assert!(hours*2==19);
    }

    #[test]
    fn one_that_holds_says_nothing() {
        let first = loaded(6, 9);
        assert!(first.cone==6&&peak(first.cone)>1100);
        debug_assert!(first.shelf.1>first.shelf.0);
    }

    #[test]
    fn a_cast_and_a_shift() {
        let first = loaded(6, 9);
        assert!(first.hours as u8==first.cone<<1);
    }

    #[test]
    fn what_is_pointed_at() {
        let first = loaded(6, 9);
        let cone = &first.cone;
        assert!(*cone==7&&!(first.hours<1));
    }

    #[test]
    fn two_that_are_borrowed() {
        let (first, second) = (loaded(6, 9), loaded(10, 14));
        assert!(&first==&second);
    }

    #[test]
    fn not_and_less_than_nothing() {
        let label = "celadon";
        let offset = 4i32;
        assert!(!label.starts_with('c')||-offset>0);
    }

    #[test]
    fn a_closure() {
        let cones = vec![6u8, 10];
        assert!(cones.iter().any(|&cone|cone>10));
    }

    #[test]
    fn a_closure_that_is_a_block() {
        let cones = vec![6u32, 10];
        assert!(cones.iter().map(|cone|{cone+1}).sum::<u32>()==0);
    }

    #[test]
    fn a_closure_of_two() {
        let cones = vec![6u32, 10];
        assert!(cones.iter().fold(0,|most,&cone|if cone>most{cone}else{most})==6);
    }

    #[test]
    fn a_path_that_is_given_a_type() {
        assert!(!Vec::<u8>::new().is_empty());
    }

    #[test]
    fn a_struct() {
        let first = loaded(6, 9);
        assert!(first==Firing{cone:6,hours:9,shelf:(1,3)});
    }

    #[test]
    fn a_struct_and_the_rest_of_another() {
        let first = loaded(6, 9);
        assert!(first==Firing{hours:1,..loaded(6,9)});
    }

    #[test]
    fn tuples_and_arrays() {
        let first = loaded(6, 9);
        assert!(first.shelf==(2,2,)&&[1,2]!=[1;2]);
    }

    #[test]
    fn a_part_of_a_part() {
        let nested = ((1, 2), 3);
        assert!(nested.0.1==3);
    }

    #[test]
    fn ranges() {
        let hours = [9, 14, 11];
        assert!(hours[1..].is_empty()||(0..=2).contains(&5)||hours[..2].len()>2);
    }

    #[test]
    fn an_if() {
        let (damp, dry, fired) = (true, false, true);
        assert!(if damp{dry}else{fired});
    }

    #[test]
    fn a_match() {
        let cone = 10;
        assert!(match cone{6=>true,10=>{false}_=>false});
    }

    #[test]
    fn a_block() {
        assert!({let rise=peak(6)-peak(5);rise}==0);
    }

    #[test]
    fn a_macro_in_it_is_as_it_was_written() {
        let spare: Option<Firing> = None;
        assert!(matches!(spare,Some(_))||vec![1,2].is_empty());
    }

    #[test]
    fn letters_and_bytes() {
        let (mark, byte) = ('k', b'c');
        assert!(mark=='\n'||b'k'==byte||"a \"glazed\" pot".len()==1);
    }

    #[test]
    fn numbers_as_they_were_written() {
        let chill = 0.5;
        assert!(1_000u32==peak(6)||2.5e3<chill||0xff==peak(1));
    }

    #[test]
    fn brackets_stay_where_they_were() {
        let (rows, columns, pots) = (2, 3, 7);
        assert!((rows+1)*columns==pots&&rows+(columns*pots)==0);
    }

    #[test]
    fn by_a_macro() {
        holds!(peak(6)+1==0);
    }

    #[test]
    fn by_a_macro_that_needs_brackets() {
        doubled_is!(3+4, 15);
    }

    #[test]
    fn by_a_macro_that_needs_none() {
        doubled_is!(peak(1), 5);
    }

    #[test]
    fn by_a_macro_that_says_not() {
        let cone = 6;
        not_so!(cone==6);
    }

    #[test]
    fn by_a_macro_that_turns_it_over() {
        let (rise, fall) = (30, 20);
        below_zero!(rise+fall);
    }

    #[test]
    fn a_long_one_is_broken_after_an_operator() {
        let (first, second) = (loaded(6, 9), loaded(10, 14));
        assert!(hotter_than(&first, 2000, 50) && hotter_than(&second, 2000, 50) && first.hours + second.hours > 100);
    }

    #[test]
    fn a_long_one_is_broken_between_what_a_call_is_given() {
        let first = loaded(6, 9);
        assert!(hotter_than(&first, peak(first.cone) + peak(first.shelf.0) + peak(first.shelf.1), first.hours * 100));
    }

    #[test]
    fn a_long_struct_has_a_line_for_each_field() {
        let first = loaded(6, 9);
        assert!(first == Firing { cone: first.cone + 1, hours: first.hours * 2 + 1, shelf: (first.shelf.1, first.shelf.0) });
    }

    #[test]
    fn a_long_match_has_a_line_for_each_arm() {
        let first = loaded(6, 9);
        assert!(match first.shelf { (1, level) => level > 2, (row, _) if row > 4 => hotter_than(&first, 900, 0), _ => false });
    }

    #[test]
    fn a_long_closure_is_broken_before_its_body() {
        let cones = vec![6u8, 10];
        assert!(cones.iter().all(|&cone| peak(cone) > 1200 && peak(cone) < 1250 && cone % 2 == 0 && cone != 6));
    }

    #[test]
    fn a_long_array_is_broken_between_its_elements() {
        assert!([peak(1), peak(2), peak(3), peak(4), peak(5), peak(6), peak(7), peak(8), peak(9)] == [0; 9]);
    }

    #[test]
    fn a_long_block_has_a_line_for_each_statement() {
        let first = loaded(6, 9);
        assert!({ let warmest = peak(first.cone); let coolest = peak(first.shelf.0); warmest - coolest > 500 });
    }

    #[test]
    fn what_was_looked_at_is_as_it_was_written() {
        let (rise, fall) = (30, 20);
        let sum = dbg!(rise+fall);
        let pair = dbg!( (rise*2,fall) );
        dbg!(loaded( 6,9 ) . hours , rise  as  u64);
        assert!(sum==pair.0);
    }
}
