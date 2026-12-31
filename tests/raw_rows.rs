// Raw pointers that are stepped along a row: `as_ptr`, `add`, `offset_from`,
// slices made of a pointer and a length, and copies from place to place.

use std::ptr;
use std::slice;

fn sum(row: &[i32]) -> i32 {
    let mut at = row.as_ptr();
    let end = unsafe { at.add(row.len()) };
    let mut total = 0;
    while at < end {
        unsafe {
            total += *at;
            at = at.add(1);
        }
    }
    total
}

fn turned_round<T>(row: &mut [T]) {
    if row.is_empty() {
        return;
    }
    let mut low = row.as_mut_ptr();
    let mut high = unsafe { low.add(row.len() - 1) };
    while low < high {
        unsafe {
            ptr::swap(low, high);
            low = low.offset(1);
            high = high.sub(1);
        }
    }
}

fn halves<T>(row: &mut [T]) -> (&mut [T], &mut [T]) {
    let (len, half) = (row.len(), row.len() / 2);
    let start = row.as_mut_ptr();
    unsafe {
        (
            slice::from_raw_parts_mut(start, half),
            slice::from_raw_parts_mut(start.add(half), len - half),
        )
    }
}

#[derive(Debug, Clone)]
struct Crate {
    mark: String,
    weight: u32,
}

/// Puts `new` at `at`, and moves what is after it one place on.
fn put_in<T>(stack: &mut Vec<T>, at: usize, new: T) {
    let len = stack.len();
    assert!(at <= len);
    stack.reserve(1);
    unsafe {
        let place = stack.as_mut_ptr().add(at);
        ptr::copy(place, place.add(1), len - at);
        ptr::write(place, new);
        stack.set_len(len + 1);
    }
}

fn taken_out<T>(stack: &mut Vec<T>, at: usize) -> T {
    let len = stack.len();
    assert!(at < len);
    unsafe {
        let place = stack.as_mut_ptr().add(at);
        let old = ptr::read(place);
        ptr::copy(place.add(1), place, len - at - 1);
        stack.set_len(len - 1);
        old
    }
}

/// Where the first `wanted` is, by how far the pointer to it is from the start.
fn place_of(text: &str, wanted: u8) -> Option<usize> {
    let start = text.as_ptr();
    let mut at = start;
    for _ in 0..text.len() {
        unsafe {
            if *at == wanted {
                return Some(at.offset_from(start) as usize);
            }
            at = at.add(1);
        }
    }
    None
}

fn first_word(text: &str) -> &str {
    let end = place_of(text, b' ').unwrap_or(text.len());
    unsafe { std::str::from_utf8_unchecked(slice::from_raw_parts(text.as_ptr(), end)) }
}

fn main() {
    println!("{} {}", sum(&[4, 8, 15, 16, 23, 42]), sum(&[]));

    let mut letters = ['a', 'b', 'c', 'd', 'e'];
    turned_round(&mut letters);
    println!("{letters:?}");
    let mut names = vec![String::from("Ada"), String::from("Bo"), String::from("Cy")];
    turned_round(&mut names[1..]);
    println!("{names:?}");

    let mut row = [1, 2, 3, 4, 5];
    let (left, right) = halves(&mut row);
    left[0] += right[2];
    right[0] *= 10;
    std::mem::swap(&mut left[1], &mut right[1]);
    println!("{left:?} {right:?}");
    println!("{row:?}");

    // a row of structs, each looked at and changed where it is
    let mut stack = vec![
        Crate {
            mark: "tea".to_string(),
            weight: 3,
        },
        Crate {
            mark: "salt".to_string(),
            weight: 9,
        },
    ];
    put_in(
        &mut stack,
        1,
        Crate {
            mark: "rope".to_string(),
            weight: 5,
        },
    );
    put_in(
        &mut stack,
        3,
        Crate {
            mark: "tar".to_string(),
            weight: 7,
        },
    );
    unsafe {
        let first = stack.as_mut_ptr();
        (*first).weight += 100;
        (*first.add(2)).mark.push('!');
        let last = &mut *first.add(3);
        last.weight = 1;
    }
    let out = taken_out(&mut stack, 0);
    println!("{out:?}");
    println!("{stack:?}");

    // two pointers to one place, come to from both ends, and one to an item
    let row = [10u8, 20, 30, 40];
    let (start, third) = (row.as_ptr(), &row[2] as *const u8);
    unsafe {
        println!("{} {}", start.add(2) == third, *third.sub(1));
        println!("{} {}", third.offset_from(start), start.offset_from(third));
        println!("{}", start.add(4).offset(-1).read());
    }
    let range = row.as_ptr_range();
    println!("{} {}", range.contains(&third), range.start == start);

    // copies: into another row, and over a part of the same one
    let from = [1, 2, 3, 4, 5, 6];
    let mut to = [0; 6];
    unsafe {
        ptr::copy_nonoverlapping(from.as_ptr().add(1), to.as_mut_ptr(), 3);
        println!("{to:?}");
        let to = to.as_mut_ptr();
        to.add(4).write(9);
        to.copy_to(to.add(1), 5);
    }
    println!("{to:?}");

    println!(
        "{:?} {:?}",
        place_of("over the bar", b't'),
        place_of("over", b'z')
    );
    println!("{} {}", first_word("high water"), first_word("ebb"));

    // no check of the index: here it is one that is there
    let mut depths = vec![7, 5, 3];
    unsafe {
        *depths.get_unchecked_mut(1) += 1;
        println!(
            "{} {:?}",
            depths.get_unchecked(1),
            depths.get_unchecked(1..)
        );
    }
    // an empty slice may be made of a pointer to nothing
    let none: &[u64] = unsafe { slice::from_raw_parts(ptr::NonNull::dangling().as_ptr(), 0) };
    println!("{none:?} {}", none.len());
}
