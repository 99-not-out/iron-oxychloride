// Two ends of a connection on this machine: std::net's TcpListener and TcpStream.
use std::io::{self, BufRead, BufReader, ErrorKind, Read, Write};
use std::net::{Shutdown, SocketAddr, TcpListener, TcpStream, ToSocketAddrs};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

fn pair() -> io::Result<(TcpStream, TcpStream)> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    let near = TcpStream::connect(listener.local_addr()?)?;
    let (far, from) = listener.accept()?;
    assert_eq!(from, near.local_addr()?);
    assert_eq!(far.local_addr()?, near.peer_addr()?);
    Ok((near, far))
}

// lines are answered until the other end is shut
fn harbour(listener: TcpListener, ships: usize) -> io::Result<Vec<String>> {
    let mut log = Vec::new();
    for stream in listener.incoming().take(ships) {
        let mut stream = stream?;
        let lines = BufReader::new(stream.try_clone()?).lines();
        for line in lines {
            let line = line?;
            writeln!(stream, "{} is berthed", line)?;
            log.push(line);
        }
        stream.write_all(b"closed\n")?;
    }
    Ok(log)
}

fn answered<A: ToSocketAddrs>(at: A, ships: &[&str]) -> io::Result<String> {
    let mut stream = TcpStream::connect(at)?;
    for ship in ships {
        stream.write_all(ship.as_bytes())?;
        stream.write_all(b"\n")?;
    }
    stream.shutdown(Shutdown::Write)?;
    let mut answer = String::new();
    stream.read_to_string(&mut answer)?;
    Ok(answer)
}

fn talk() -> io::Result<()> {
    let listener = TcpListener::bind(("127.0.0.1", 0))?;
    let at = listener.local_addr()?;
    println!("{} {}", at.ip(), at.port() > 0);
    let port = thread::spawn(move || harbour(listener, 3));
    print!("{}", answered(at, &["Tern", "Gannet"])?);
    print!("{}", answered(("127.0.0.1", at.port()), &[])?);
    print!(
        "{}",
        answered(format!("localhost:{}", at.port()).as_str(), &["Skua"])?
    );
    println!("{:?}", port.join().unwrap()?);
    Ok(())
}

// what there is is given, and a clone goes on where the first left off
fn pieces() -> io::Result<()> {
    let (mut near, mut far) = pair()?;
    println!("{}", far.write(b"abcdef")?);
    far.flush()?;
    let mut row = [0; 4];
    println!("{} {:?}", near.peek(&mut row)?, row);
    // (while there is something: where there is nothing, Linux waits for it)
    println!("{}", near.read(&mut [])?);
    println!("{} {:?}", near.read(&mut row[..1])?, row);
    let mut other = near.try_clone()?;
    println!("{} {:?}", other.read(&mut row)?, row);
    println!("{} {:?}", (&near).read(&mut row)?, row);
    far.write_all(&[7; 3])?;
    drop(far);
    println!("{:?}", near.read_exact(&mut row).map_err(|e| e.kind()));
    println!("{}", near.read(&mut row)?);
    let mut all = Vec::new();
    println!("{} {:?}", other.read_to_end(&mut all)?, all);
    Ok(())
}

fn limits() -> io::Result<()> {
    let (mut near, mut far) = pair()?;
    println!("{:?} {:?}", near.read_timeout()?, near.write_timeout()?);
    near.set_read_timeout(Some(Duration::from_millis(30)))?;
    near.set_write_timeout(Some(Duration::new(2, 500_000_000)))?;
    println!("{:?} {:?}", near.read_timeout()?, near.write_timeout()?);
    println!("{:?}", near.read(&mut [0; 8]).map_err(|e| e.kind()));
    far.write_all(b"late")?;
    let mut row = [0; 8];
    println!("{} {:?}", near.read(&mut row)?, &row[..4]);
    near.set_read_timeout(None)?;
    println!("{:?}", near.read_timeout()?);
    println!("{:?}", near.set_read_timeout(Some(Duration::ZERO)));
    println!("{:?}", near.set_write_timeout(Some(Duration::ZERO)));
    // less than the system can count is as little as it can
    near.set_read_timeout(Some(Duration::from_nanos(1)))?;
    let least = near.read_timeout()?.unwrap();
    println!("{}", !least.is_zero() && least < Duration::from_millis(20));

    near.set_nodelay(true)?;
    far.set_ttl(42)?;
    println!("{} {} {}", near.nodelay()?, far.nodelay()?, far.ttl()?);
    println!("{:?}", near.take_error()?.is_none());
    near.set_nonblocking(true)?;
    let waited = near.read(&mut row).unwrap_err();
    println!(
        "{:?} {}",
        waited.kind(),
        waited.kind() == ErrorKind::WouldBlock
    );
    Ok(())
}

fn refusals() -> io::Result<()> {
    let free = TcpListener::bind("127.0.0.1:0")?.local_addr()?;
    println!("{:?}", TcpStream::connect(free).map(|_| ()));
    println!(
        "{:?}",
        TcpStream::connect_timeout(&free, Duration::from_secs(1)).map(|_| ())
    );
    println!(
        "{:?}",
        TcpStream::connect_timeout(&free, Duration::ZERO).map(|_| ())
    );
    let none: &[SocketAddr] = &[];
    println!("{:?}", TcpStream::connect(none).map(|_| ()));
    println!("{:?}", TcpStream::connect("nowhere").map(|_| ()));
    println!("{:?}", TcpStream::connect("nowhere:port").map(|_| ()));
    let taken = TcpListener::bind("127.0.0.1:0")?;
    println!("{:?}", TcpListener::bind(taken.local_addr()?).map(|_| ()));
    let there = TcpStream::connect(&[free, taken.local_addr()?][..])?;
    println!("{}", there.peer_addr()? == taken.local_addr()?);
    let soon = TcpStream::connect_timeout(&taken.local_addr()?, Duration::from_secs(5))?;
    println!("{}", soon.peer_addr()? == taken.local_addr()?);
    taken.set_nonblocking(true)?;
    taken.accept()?;
    taken.accept()?;
    println!("{:?}", taken.accept().map(|_| ()).map_err(|e| e.kind()));

    let (mut near, far) = pair()?;
    drop(far);
    let mut broken = Ok(());
    for _ in 0..50 {
        broken = near.write_all(&[1; 1024]);
        if broken.is_err() {
            break;
        }
        thread::sleep(Duration::from_millis(2));
    }
    println!(
        "{}",
        matches!(
            broken.unwrap_err().kind(),
            ErrorKind::BrokenPipe | ErrorKind::ConnectionReset
        )
    );
    Ok(())
}

// a connection is shut when its owner is done with it, wherever that is
struct Boat {
    name: &'static str,
    line: TcpStream,
}

fn owners() -> io::Result<()> {
    let (near, mut far) = pair()?;
    let boat = Boat {
        name: "Kittiwake",
        line: near,
    };
    writeln!(&boat.line, "{}", boat.name)?;
    drop(boat);
    let mut said = String::new();
    println!("{} {:?}", far.read_to_string(&mut said)?, said);

    let (mut near, far) = pair()?;
    {
        let mut lent: Box<dyn Write> = Box::new(&mut near);
        lent.write_all(b"lent, ")?;
    }
    near.write_all(b"and still there")?;
    let kept: Box<dyn Write + Send> = Box::new(near);
    let (tell, told) = mpsc::channel();
    thread::spawn(move || {
        let mut said = Vec::new();
        let n = io::copy(&mut &far, &mut said);
        tell.send((n.unwrap(), String::from_utf8(said).unwrap()))
            .unwrap();
    });
    drop(kept);
    println!("{:?}", told.recv().unwrap());
    Ok(())
}

fn much() -> io::Result<()> {
    let (near, mut far) = pair()?;
    let sender = thread::spawn(move || -> io::Result<()> {
        let mut near = near;
        let row: Vec<u8> = (0..300_000u32).map(|n| (n % 251) as u8).collect();
        near.write_all(&row)
    });
    let mut head = vec![0; 100_000];
    far.read_exact(&mut head)?;
    let mut rest = Vec::new();
    far.read_to_end(&mut rest)?;
    sender.join().unwrap()?;
    let right = head
        .iter()
        .chain(&rest)
        .zip(0u32..)
        .all(|(&byte, n)| byte == (n % 251) as u8);
    println!("{} {} {}", head.len(), rest.len(), right);
    Ok(())
}

fn main() -> io::Result<()> {
    talk()?;
    pieces()?;
    limits()?;
    refusals()?;
    owners()?;
    much()?;
    let (near, far) = pair()?;
    let shown = format!("{:?}", near);
    let (a, b) = (near.local_addr()?, near.peer_addr()?);
    println!(
        "{}",
        shown.starts_with(&format!("TcpStream {{ addr: {}, peer: {}, fd: ", a, b))
    );
    drop(far);
    Ok(())
}
