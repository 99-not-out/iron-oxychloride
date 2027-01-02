// A pointer to an element that is cast to one to an array is to as many of
// them as stand there.

use std::mem::MaybeUninit;

// Digits are written from the end of a buffer, two at a time.
struct Digits {
    bytes: [MaybeUninit<u8>; 10],
}

impl Digits {
    fn new() -> Self {
        Digits {
            bytes: [MaybeUninit::uninit(); 10],
        }
    }

    fn write(&mut self, mut n: u32) -> &str {
        let start = self.bytes.as_mut_ptr();
        let mut at = 10;
        unsafe {
            while n >= 10 {
                at -= 2;
                let pair = &mut *start.add(at).cast::<[MaybeUninit<u8>; 2]>();
                pair[0].write(b'0' + (n / 10 % 10) as u8);
                pair[1].write(b'0' + (n % 10) as u8);
                n /= 100;
            }
            if n > 0 || at == 10 {
                at -= 1;
                *start.add(at).cast::<[u8; 1]>() = [b'0' + n as u8];
            }
            let text = std::slice::from_raw_parts(start.add(at).cast::<u8>(), 10 - at);
            std::str::from_utf8_unchecked(text)
        }
    }
}

fn main() {
    let mut digits = Digits::new();
    println!(
        "{} {}",
        digits.write(0).to_string(),
        digits.write(70).to_string()
    );
    println!(
        "{} {}",
        digits.write(12345).to_string(),
        digits.write(u32::MAX).to_string()
    );

    // written through one
    let mut row = [1u16, 2, 3, 4, 5, 6, 7, 8];
    let start = row.as_mut_ptr();
    unsafe {
        let part = &mut *start.add(2).cast::<[u16; 3]>();
        part[0] = 30;
        *part = [part[0], 40, part[1]];
        println!("{part:?} {}", part.len());
        let pairs = start as *mut [u16; 2];
        *pairs.add(3) = [70, 80];
        (*pairs)[1] = 20;
        pairs.add(1).write([33, 44]);
        println!("{:?} {:?}", *pairs, pairs.add(1).read());
        std::ptr::swap(pairs, pairs.add(3));
    }
    println!("{row:?}");

    // from one array to the next, and how far that is
    let pairs = row.as_ptr().cast::<[u16; 2]>();
    unsafe {
        let last = pairs.add(3);
        println!("{} {:?}", last.offset_from(pairs), *last.sub(1));
        let mut at = pairs;
        while at != last {
            print!("{} ", (*at)[0]);
            at = at.add(1);
        }
        println!();
        println!("{}", last.cast::<u16>() == row.as_ptr().add(6));
        println!("{}", last as usize - pairs as usize);
        println!("{:?}", std::slice::from_raw_parts(pairs, 3));
        println!("{}", pairs < last);
    }

    // of what is no number
    let mut names = ["a", "b", "c", "d"].map(String::from);
    let pair = names.as_mut_ptr().cast::<[String; 2]>();
    unsafe {
        (*pair.add(1))[0].push('!');
        (*pair).swap(0, 1);
        println!("{:?}", &*pair.add(1));
    }
    println!("{names:?}");
    let letters = ['w', 'x', 'y', 'z'];
    let pair = &letters[1] as *const char as *const [char; 2];
    println!("{:?}", unsafe { *pair });
}
