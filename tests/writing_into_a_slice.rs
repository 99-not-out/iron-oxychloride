// A `&mut [u8]` is a writer: what is written goes into it from the front, and
// what it refers to afterwards is the room that is left.

use std::io::{self, BufWriter, Cursor, Write};

fn stamp(mut to: &mut [u8]) -> io::Result<usize> {
    to.write_all(b"no")?;
    let taken = to.write(b". 4711")?;
    to.flush()?;
    Ok(taken)
}

fn label<W: Write>(mut to: W, number: u32) -> io::Result<()> {
    write!(to, "#{}", number)?;
    to.write_all(b";")
}

fn both(to: &mut dyn Write) -> io::Result<()> {
    to.write_all(b"<")?;
    write!(to, "{}", 'é')
}

struct Packet<'a> {
    room: &'a mut [u8],
    sent: usize,
}

impl Packet<'_> {
    fn put(&mut self, bytes: &[u8]) -> bool {
        let fits = self.room.write_all(bytes).is_ok();
        self.sent += 1;
        fits
    }
}

fn main() {
    // An array, a Vec and a part of one, with more room than is asked for,
    // just enough, and not enough.
    let mut wide = [b'-'; 10];
    println!("{:?} {:?}", stamp(&mut wide).unwrap(), wide);
    let mut short = vec![b'-'; 4];
    println!("{:?} {:?}", stamp(&mut short).unwrap(), short);
    println!("{:?} {:?}", stamp(&mut short[2..]).unwrap(), short);
    let failed = stamp(&mut short[3..]).unwrap_err();
    println!("{:?}: {} {:?}", failed.kind(), failed, short);

    // What is left of the slice says how much was written.
    let mut page = [0u8; 8];
    let mut rest = &mut page[..];
    write!(rest, "{:03}", 7).unwrap();
    println!("{} left", rest.len());
    rest[0] = b'!';
    println!("{:?}", rest);
    let over = write!(rest, "{}", 123456);
    println!("{:?} {} left", over.map_err(|e| e.kind()), rest.len());
    println!("{:?}", page);

    // Handed over whole, lent, and behind a `dyn Write`.
    let mut tag = [b' '; 6];
    label(&mut tag[..], 12).unwrap();
    println!("{:?}", String::from_utf8_lossy(&tag));
    let mut rest = &mut tag[3..];
    label(&mut rest, 5).unwrap();
    println!("{} left", rest.len());
    println!("{:?}", String::from_utf8_lossy(&tag));
    let mut rest = &mut tag[1..];
    both(&mut rest).unwrap();
    println!("{} left", rest.len());
    println!("{:?}", String::from_utf8_lossy(&tag));
    {
        let mut boxed: Box<dyn Write + '_> = Box::new(&mut tag[..]);
        boxed.write_all(b"ab").unwrap();
        boxed.write_all(b"c").unwrap();
    }
    println!("{:?}", String::from_utf8_lossy(&tag));

    // In a field.
    let mut frame = [0u8; 5];
    let mut packet = Packet {
        room: &mut frame,
        sent: 0,
    };
    println!("{} {}", packet.put(&[1, 2, 3]), packet.put(&[4, 5, 6]));
    println!("{} {}", packet.sent, packet.room.is_empty());
    println!("{:?}", frame);

    // With a buffer or a Cursor around it, and as what is copied into.
    let mut held = [b'.'; 6];
    {
        let mut buffered = BufWriter::new(&mut held[..]);
        buffered.write_all(b"xy").unwrap();
        writeln!(buffered, "z").unwrap();
        buffered.flush().unwrap();
        println!("{}", buffered.get_ref().len());
    }
    println!("{:?}", held);
    {
        let mut cursor = Cursor::new(&mut held[..]);
        cursor.set_position(4);
        println!("{:?} {}", cursor.write(b"qrst").unwrap(), cursor.position());
        println!("{:?}", cursor.write(b"u").unwrap());
        println!("{:?}", cursor.write_all(b"u").map_err(|e| e.to_string()));
    }
    println!("{:?}", held);
    let mut rest = &mut held[1..];
    println!("{}", io::copy(&mut &b"mn"[..], &mut rest).unwrap());
    println!("{} {:?}", rest.len(), held);
}
