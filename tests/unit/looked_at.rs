// `dbg!` of no thing, of one thing and of several: what each says where a test fails, and
// what each gives back.

#[derive(Debug, Clone, PartialEq)]
struct Crate {
    of: String,
    count: u32,
}

fn stacked(count: u32) -> Crate {
    Crate { of: String::from("apples"), count }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn several_come_back_as_a_tuple() {
        let (count, label) = dbg!(stacked(3).count, "pears");
        assert_eq!(count, 3);
        assert_eq!(label, "pears");
        let (a, b, c) = dbg!(1u8, 2.5f32, 'k');
        assert_eq!(a as f32 + b, 3.5);
        assert_eq!(c, 'k');
    }

    #[test]
    fn several_are_said_one_to_a_line() {
        let crates = vec![stacked(2), stacked(9)];
        let heavy = 40;
        dbg!(&crates[0].count, &heavy);
        dbg!(crates.len(), heavy * 2, crates[1].of.as_str(),);
        assert!(crates.is_empty(), "there are {} crates", crates.len());
    }

    #[test]
    fn one_is_said_with_all_its_parts() {
        let top = dbg!(stacked(5));
        let pair = dbg!((top.count, Some(&top.of)));
        assert_eq!(pair.0, 6);
    }

    #[test]
    fn none_says_where() {
        dbg!();
        let nothing: () = dbg!();
        assert_eq!(format!("{:?}", nothing), "[]");
    }

    #[test]
    fn what_comes_back_is_what_went_in() {
        let moved = stacked(1);
        let (same, more) = dbg!(moved, stacked(2));
        assert_eq!(same.count + more.count, 3);
        let mut n = 0;
        let (x, y) = dbg!(
            {
                n += 1;
                n
            },
            {
                n += 10;
                n
            }
        );
        assert_eq!((x, y, n), (1, 11, 11));
    }
}
