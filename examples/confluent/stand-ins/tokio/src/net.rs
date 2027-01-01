//! TCP. A thread reads what comes over a connection, and another takes the
//! connections that come to a listener, each into a queue that the tasks look at.

use std::collections::VecDeque;
use std::io::{self, ErrorKind, IoSlice, Read, Write};
use std::net::{self, Shutdown, SocketAddr, ToSocketAddrs};
use std::pin::Pin;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::task::{Context, Poll, Waker};
use std::thread;

use crate::io::{AsyncRead, AsyncWrite, ReadBuf};
use crate::task::spawn_blocking;

/// How much is read before somebody takes it.
const ROOM: usize = 1 << 20;
const AT_ONCE: usize = 1 << 16;

/// What has come over a connection and was not taken yet.
#[derive(Default)]
struct Incoming {
    state: Mutex<Queue>,
    taken: Condvar,
}

#[derive(Default)]
struct Queue {
    rows: VecDeque<Vec<u8>>,
    /// how much of the first row was taken, and how much there is in all
    from: usize,
    count: usize,
    /// what came after the last of it: the end, or an error
    end: Option<Option<ErrorKind>>,
    waiting: Vec<Waker>,
}

impl Incoming {
    fn read_on(&self, mut socket: net::TcpStream) {
        let mut row = vec![0; AT_ONCE];
        loop {
            let read = socket.read(&mut row);
            let waiting = {
                let mut queue = self.state.lock().unwrap();
                match read {
                    Ok(0) => queue.end = Some(None),
                    Ok(count) => {
                        queue.rows.push_back(row[..count].to_vec());
                        queue.count += count;
                    }
                    Err(error) if error.kind() == ErrorKind::Interrupted => continue,
                    Err(error) => queue.end = Some(Some(error.kind())),
                }
                std::mem::take(&mut queue.waiting)
            };
            waiting.into_iter().for_each(Waker::wake);
            let mut queue = self.state.lock().unwrap();
            while queue.end.is_none() && queue.count >= ROOM {
                queue = self.taken.wait(queue).unwrap();
            }
            if queue.end.is_some() {
                return;
            }
        }
    }

    fn poll_ready(&self, cx: &mut Context<'_>) -> Poll<()> {
        let mut queue = self.state.lock().unwrap();
        if queue.count > 0 || queue.end.is_some() {
            return Poll::Ready(());
        }
        if !queue.waiting.iter().any(|waker| waker.will_wake(cx.waker())) {
            queue.waiting.push(cx.waker().clone());
        }
        Poll::Pending
    }

    fn take(&self, into: &mut [u8]) -> io::Result<usize> {
        let mut queue = self.state.lock().unwrap();
        if queue.count == 0 {
            return match queue.end {
                Some(None) => Ok(0),
                Some(Some(kind)) => Err(kind.into()),
                None => Err(ErrorKind::WouldBlock.into()),
            };
        }
        let mut filled = 0;
        while filled < into.len() && queue.count > 0 {
            let from = queue.from;
            let row = &queue.rows[0];
            let count = (row.len() - from).min(into.len() - filled);
            into[filled..filled + count].copy_from_slice(&row[from..from + count]);
            let whole = from + count == row.len();
            filled += count;
            queue.count -= count;
            queue.from = if whole { 0 } else { from + count };
            if whole {
                queue.rows.pop_front();
            }
        }
        self.taken.notify_one();
        Ok(filled)
    }

    fn close(&self) {
        let mut queue = self.state.lock().unwrap();
        queue.end.get_or_insert(None);
        self.taken.notify_one();
    }
}

#[derive(Default)]
struct Reader(OnceLock<Arc<Incoming>>);

pub struct TcpStream {
    socket: net::TcpStream,
    /// what reads it, once somebody has asked for what there is to read
    reader: Reader,
}

impl std::fmt::Debug for TcpStream {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        self.socket.fmt(f)
    }
}

impl TcpStream {
    fn over(socket: net::TcpStream) -> TcpStream {
        TcpStream { socket, reader: Reader::default() }
    }

    pub async fn connect<A: ToSocketAddrs + Send + 'static>(address: A) -> io::Result<TcpStream> {
        let socket = spawn_blocking(move || net::TcpStream::connect(address)).await??;
        Ok(TcpStream::over(socket))
    }

    pub fn from_std(socket: net::TcpStream) -> io::Result<TcpStream> {
        Ok(TcpStream::over(socket))
    }

    fn incoming(&self) -> io::Result<&Arc<Incoming>> {
        if let Some(incoming) = self.reader.0.get() {
            return Ok(incoming);
        }
        let socket = self.socket.try_clone()?;
        Ok(self.reader.0.get_or_init(|| {
            let incoming = Arc::new(Incoming::default());
            let theirs = incoming.clone();
            thread::spawn(move || theirs.read_on(socket));
            incoming
        }))
    }

    pub fn poll_read_ready(&self, cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        self.incoming()?.poll_ready(cx).map(Ok)
    }

    /// (A write waits, if it has to, where it is done. So it can always be.)
    pub fn poll_write_ready(&self, _cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Poll::Ready(Ok(()))
    }

    pub async fn readable(&self) -> io::Result<()> {
        std::future::poll_fn(|cx| self.poll_read_ready(cx)).await
    }

    pub async fn writable(&self) -> io::Result<()> {
        Ok(())
    }

    pub fn try_read(&self, row: &mut [u8]) -> io::Result<usize> {
        self.incoming()?.take(row)
    }

    pub fn try_write(&self, bytes: &[u8]) -> io::Result<usize> {
        (&self.socket).write(bytes)
    }

    pub fn try_write_vectored(&self, rows: &[IoSlice<'_>]) -> io::Result<usize> {
        let mut count = 0;
        for row in rows {
            (&self.socket).write_all(row)?;
            count += row.len();
        }
        Ok(count)
    }

    pub fn peer_addr(&self) -> io::Result<SocketAddr> {
        self.socket.peer_addr()
    }

    pub fn local_addr(&self) -> io::Result<SocketAddr> {
        self.socket.local_addr()
    }

    pub fn nodelay(&self) -> io::Result<bool> {
        self.socket.nodelay()
    }

    pub fn set_nodelay(&self, nodelay: bool) -> io::Result<()> {
        self.socket.set_nodelay(nodelay)
    }
}

impl Drop for TcpStream {
    fn drop(&mut self) {
        if let Some(incoming) = self.reader.0.get() {
            // (the thread that reads has the socket too, and is to let go of it)
            incoming.close();
            let _ = self.socket.shutdown(Shutdown::Both);
        }
    }
}

impl AsyncRead for TcpStream {
    fn poll_read(self: Pin<&mut Self>, cx: &mut Context<'_>, buf: &mut ReadBuf<'_>) -> Poll<io::Result<()>> {
        if self.poll_read_ready(cx)?.is_pending() {
            return Poll::Pending;
        }
        let count = self.try_read(buf.initialize_unfilled())?;
        buf.advance(count);
        Poll::Ready(Ok(()))
    }
}

impl AsyncWrite for TcpStream {
    fn poll_write(self: Pin<&mut Self>, _cx: &mut Context<'_>, bytes: &[u8]) -> Poll<io::Result<usize>> {
        Poll::Ready(self.try_write(bytes))
    }

    fn poll_flush(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Poll::Ready(Ok(()))
    }

    fn poll_shutdown(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<io::Result<()>> {
        Poll::Ready(self.socket.shutdown(Shutdown::Write))
    }
}

/// A connection that is to be made. `std` makes one in a single step, and has no
/// way to say beforehand how large its buffers are to be, or that it is to be
/// kept alive: those are taken note of by nobody.
#[derive(Debug, Default)]
pub struct TcpSocket {
    nodelay: AtomicBool,
}

impl TcpSocket {
    pub fn new_v4() -> io::Result<TcpSocket> {
        Ok(TcpSocket::default())
    }

    pub fn new_v6() -> io::Result<TcpSocket> {
        Ok(TcpSocket::default())
    }

    pub fn set_keepalive(&self, _keepalive: bool) -> io::Result<()> {
        Ok(())
    }

    pub fn set_send_buffer_size(&self, _size: u32) -> io::Result<()> {
        Ok(())
    }

    pub fn set_recv_buffer_size(&self, _size: u32) -> io::Result<()> {
        Ok(())
    }

    pub fn set_nodelay(&self, nodelay: bool) -> io::Result<()> {
        self.nodelay.store(nodelay, Ordering::SeqCst);
        Ok(())
    }

    pub async fn connect(self, address: SocketAddr) -> io::Result<TcpStream> {
        let stream = TcpStream::connect(address).await?;
        stream.set_nodelay(self.nodelay.load(Ordering::SeqCst))?;
        Ok(stream)
    }
}

/// The connections that have come and were not accepted yet.
#[derive(Default)]
struct Arrivals {
    state: Mutex<(VecDeque<io::Result<(net::TcpStream, SocketAddr)>>, Vec<Waker>)>,
    closed: AtomicBool,
}

pub struct TcpListener {
    listener: net::TcpListener,
    arrivals: OnceLock<Arc<Arrivals>>,
}

impl TcpListener {
    pub async fn bind<A: ToSocketAddrs>(address: A) -> io::Result<TcpListener> {
        Ok(TcpListener { listener: net::TcpListener::bind(address)?, arrivals: OnceLock::new() })
    }

    pub fn local_addr(&self) -> io::Result<SocketAddr> {
        self.listener.local_addr()
    }

    fn arrivals(&self) -> io::Result<&Arc<Arrivals>> {
        if let Some(arrivals) = self.arrivals.get() {
            return Ok(arrivals);
        }
        let listener = self.listener.try_clone()?;
        Ok(self.arrivals.get_or_init(|| {
            let arrivals = Arc::new(Arrivals::default());
            let theirs = arrivals.clone();
            thread::spawn(move || loop {
                let arrived = listener.accept();
                if theirs.closed.load(Ordering::SeqCst) {
                    return;
                }
                let waiting = {
                    let mut state = theirs.state.lock().unwrap();
                    state.0.push_back(arrived);
                    std::mem::take(&mut state.1)
                };
                waiting.into_iter().for_each(Waker::wake);
            });
            arrivals
        }))
    }

    pub fn poll_accept(&self, cx: &mut Context<'_>) -> Poll<io::Result<(TcpStream, SocketAddr)>> {
        let mut state = self.arrivals()?.state.lock().unwrap();
        match state.0.pop_front() {
            Some(arrived) => Poll::Ready(arrived.map(|(socket, from)| (TcpStream::over(socket), from))),
            None => {
                state.1.push(cx.waker().clone());
                Poll::Pending
            }
        }
    }

    pub async fn accept(&self) -> io::Result<(TcpStream, SocketAddr)> {
        std::future::poll_fn(|cx| self.poll_accept(cx)).await
    }
}

impl Drop for TcpListener {
    fn drop(&mut self) {
        if let Some(arrivals) = self.arrivals.get() {
            // (the thread that waits for the next connection is given one)
            arrivals.closed.store(true, Ordering::SeqCst);
            if let Ok(address) = self.local_addr() {
                let _ = net::TcpStream::connect(address);
            }
        }
    }
}

/// The addresses of a `"host:port"`.
pub async fn lookup_host<A>(host: A) -> io::Result<std::vec::IntoIter<SocketAddr>>
where
    A: ToSocketAddrs + Send + 'static,
{
    let found = spawn_blocking(move || host.to_socket_addrs().map(Vec::from_iter)).await??;
    Ok(found.into_iter())
}
