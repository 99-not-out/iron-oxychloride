//! Rows that are taken apart into a pointer and a length, and put together again.

use std::mem::{ManuallyDrop, MaybeUninit};
use std::ptr::{self, NonNull};
use std::slice;

#[derive(Debug)]
struct Reel(u8);

impl Drop for Reel {
    fn drop(&mut self) {
        println!("  reel {} is gone", self.0);
    }
}

#[repr(transparent)]
#[derive(Debug, Clone)]
struct Tag(String);

/// A row of a length that is set once: what a Box<[T]> is, by hand.
struct Row<T> {
    start: NonNull<T>,
    len: usize,
}

impl<T> Row<T> {
    fn new(items: Vec<T>) -> Self {
        let items: *mut [T] = Box::into_raw(items.into_boxed_slice());
        Row {
            start: NonNull::new(items as *mut T).expect("a row is somewhere"),
            len: items.len(),
        }
    }

    fn as_slice(&self) -> &[T] {
        unsafe { slice::from_raw_parts(self.start.as_ptr(), self.len) }
    }

    fn as_mut_slice(&mut self) -> &mut [T] {
        unsafe { slice::from_raw_parts_mut(self.start.as_ptr(), self.len) }
    }
}

impl<T> Drop for Row<T> {
    fn drop(&mut self) {
        let whole = ptr::slice_from_raw_parts_mut(self.start.as_ptr(), self.len);
        drop(unsafe { Box::from_raw(whole) });
    }
}

/// Reads as a file does: into room that nothing was put in before.
fn read_into(room: &mut [MaybeUninit<u8>], from: &[u8]) -> usize {
    let count = room.len().min(from.len());
    for (place, byte) in room.iter_mut().zip(from) {
        place.write(*byte);
    }
    count
}

fn double(n: u32) -> u32 {
    n * 2
}

fn triple(n: u32) -> u32 {
    n * 3
}

fn main() {
    println!("a Vec in parts");
    let mut reels = ManuallyDrop::new(vec![Reel(1), Reel(2), Reel(3)]);
    let (start, len, capacity) = (reels.as_mut_ptr(), reels.len(), reels.capacity());
    let mut reels = unsafe { Vec::from_raw_parts(start, len, capacity) };
    reels.push(Reel(4));
    println!("{} {:?}", reels.len(), reels[2]);
    drop(reels);

    println!("as rows of another type");
    let mut names = ManuallyDrop::new(vec!["a".to_string(), "b".to_string()]);
    let seen = unsafe { slice::from_raw_parts(names.as_ptr() as *const Tag, names.len()) };
    println!("{seen:?}");
    let tags = unsafe {
        Vec::from_raw_parts(
            names.as_mut_ptr() as *mut Tag,
            names.len(),
            names.capacity(),
        )
    };
    println!(
        "{:?}",
        tags.iter().map(|tag| tag.0.as_str()).collect::<String>()
    );

    println!("the room that is left");
    let mut buffer: Vec<u8> = Vec::with_capacity(8);
    buffer.extend(b"ab");
    let count = read_into(buffer.spare_capacity_mut(), b"cde");
    unsafe { buffer.set_len(buffer.len() + count) };
    println!("{}", String::from_utf8_lossy(&buffer));

    println!("a row by hand");
    let mut row = Row::new(vec![Reel(7), Reel(8)]);
    row.as_mut_slice()[0].0 = 6;
    row.as_mut_slice().swap(0, 1);
    println!("{:?}", row.as_slice());
    drop(row);

    println!("steps of a byte");
    let numbers = [0x0201u16, 0x0403, 0x0605];
    let start = numbers.as_ptr();
    unsafe {
        println!("{:#x}", *start.byte_add(2));
        println!("{:#x}", *start.add(2).byte_sub(4));
        println!("{:#x}", start.byte_add(1).cast::<u8>().read());
        println!("{}", start.add(2).byte_offset_from(start));
    }
    println!(
        "{} {}",
        start.is_aligned(),
        start.cast::<u32>().align_offset(1)
    );

    println!("functions");
    let doubling = double as fn(u32) -> u32;
    println!(
        "{} {}",
        double as usize == double as usize,
        ptr::fn_addr_eq(doubling, triple as fn(u32) -> u32)
    );
    let hidden = triple as *const ();
    let found: fn(u32) -> u32 = unsafe { std::mem::transmute(hidden) };
    println!("{}", found(5));
}
