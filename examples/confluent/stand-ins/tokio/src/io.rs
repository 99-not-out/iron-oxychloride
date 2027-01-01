//! Reading and writing without waiting in the thread.

use std::future::Future;
use std::pin::Pin;
use std::task::{Context, Poll};

pub use std::io::{Error, ErrorKind, Result};

/// A row that is being read into, and how much of it was.
pub struct ReadBuf<'a> {
    row: &'a mut [u8],
    filled: usize,
}

impl<'a> ReadBuf<'a> {
    pub fn new(row: &'a mut [u8]) -> ReadBuf<'a> {
        ReadBuf { row, filled: 0 }
    }

    pub fn filled(&self) -> &[u8] {
        &self.row[..self.filled]
    }

    pub fn remaining(&self) -> usize {
        self.row.len() - self.filled
    }

    pub fn initialize_unfilled(&mut self) -> &mut [u8] {
        &mut self.row[self.filled..]
    }

    pub fn advance(&mut self, count: usize) {
        assert!(count <= self.remaining(), "filled must not become larger than initialized");
        self.filled += count;
    }

    #[track_caller]
    pub fn put_slice(&mut self, bytes: &[u8]) {
        self.row[self.filled..self.filled + bytes.len()].copy_from_slice(bytes);
        self.filled += bytes.len();
    }
}

pub trait AsyncRead {
    fn poll_read(self: Pin<&mut Self>, cx: &mut Context<'_>, buf: &mut ReadBuf<'_>) -> Poll<Result<()>>;
}

pub trait AsyncWrite {
    fn poll_write(self: Pin<&mut Self>, cx: &mut Context<'_>, bytes: &[u8]) -> Poll<Result<usize>>;
    fn poll_flush(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<()>>;
    fn poll_shutdown(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<()>>;
}

pub trait AsyncReadExt: AsyncRead {
    /// Reads what there is, once there is something. 0 is the end.
    fn read<'a>(&'a mut self, row: &'a mut [u8]) -> Read<'a, Self>
    where
        Self: Unpin,
    {
        Read { from: self, row }
    }

    /// Reads as much as `row` is long.
    fn read_exact<'a>(&'a mut self, row: &'a mut [u8]) -> ReadExact<'a, Self>
    where
        Self: Unpin,
    {
        ReadExact { from: self, row, filled: 0 }
    }
}

impl<R: AsyncRead + ?Sized> AsyncReadExt for R {}

pub struct Read<'a, R: ?Sized> {
    from: &'a mut R,
    row: &'a mut [u8],
}

impl<R: AsyncRead + Unpin + ?Sized> Future for Read<'_, R> {
    type Output = Result<usize>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<usize>> {
        let this = &mut *self;
        let mut buf = ReadBuf::new(this.row);
        match Pin::new(&mut *this.from).poll_read(cx, &mut buf) {
            Poll::Ready(Ok(())) => Poll::Ready(Ok(buf.filled().len())),
            Poll::Ready(Err(error)) => Poll::Ready(Err(error)),
            Poll::Pending => Poll::Pending,
        }
    }
}

pub struct ReadExact<'a, R: ?Sized> {
    from: &'a mut R,
    row: &'a mut [u8],
    filled: usize,
}

impl<R: AsyncRead + Unpin + ?Sized> Future for ReadExact<'_, R> {
    type Output = Result<usize>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<usize>> {
        let this = &mut *self;
        while this.filled < this.row.len() {
            let mut buf = ReadBuf::new(&mut this.row[this.filled..]);
            let count = match Pin::new(&mut *this.from).poll_read(cx, &mut buf) {
                Poll::Ready(Ok(())) => buf.filled().len(),
                Poll::Ready(Err(error)) => return Poll::Ready(Err(error)),
                Poll::Pending => return Poll::Pending,
            };
            if count == 0 {
                return Poll::Ready(Err(Error::new(ErrorKind::UnexpectedEof, "early eof")));
            }
            this.filled += count;
        }
        Poll::Ready(Ok(this.filled))
    }
}

pub trait AsyncWriteExt: AsyncWrite {
    fn write<'a>(&'a mut self, bytes: &'a [u8]) -> Write<'a, Self>
    where
        Self: Unpin,
    {
        Write { to: self, bytes }
    }

    fn write_all<'a>(&'a mut self, bytes: &'a [u8]) -> WriteAll<'a, Self>
    where
        Self: Unpin,
    {
        WriteAll { to: self, bytes }
    }

    fn flush(&mut self) -> Flush<'_, Self>
    where
        Self: Unpin,
    {
        Flush { to: self }
    }

    /// Nothing more will be written.
    fn shutdown(&mut self) -> Shutdown<'_, Self>
    where
        Self: Unpin,
    {
        Shutdown { to: self }
    }
}

impl<W: AsyncWrite + ?Sized> AsyncWriteExt for W {}

pub struct Write<'a, W: ?Sized> {
    to: &'a mut W,
    bytes: &'a [u8],
}

impl<W: AsyncWrite + Unpin + ?Sized> Future for Write<'_, W> {
    type Output = Result<usize>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<usize>> {
        let bytes = self.bytes;
        Pin::new(&mut *self.to).poll_write(cx, bytes)
    }
}

pub struct WriteAll<'a, W: ?Sized> {
    to: &'a mut W,
    bytes: &'a [u8],
}

impl<W: AsyncWrite + Unpin + ?Sized> Future for WriteAll<'_, W> {
    type Output = Result<()>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<()>> {
        while !self.bytes.is_empty() {
            let bytes = self.bytes;
            match Pin::new(&mut *self.to).poll_write(cx, bytes) {
                Poll::Ready(Ok(0)) => return Poll::Ready(Err(ErrorKind::WriteZero.into())),
                Poll::Ready(Ok(count)) => self.bytes = &bytes[count..],
                Poll::Ready(Err(error)) => return Poll::Ready(Err(error)),
                Poll::Pending => return Poll::Pending,
            }
        }
        Poll::Ready(Ok(()))
    }
}

pub struct Flush<'a, W: ?Sized> {
    to: &'a mut W,
}

impl<W: AsyncWrite + Unpin + ?Sized> Future for Flush<'_, W> {
    type Output = Result<()>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<()>> {
        Pin::new(&mut *self.to).poll_flush(cx)
    }
}

pub struct Shutdown<'a, W: ?Sized> {
    to: &'a mut W,
}

impl<W: AsyncWrite + Unpin + ?Sized> Future for Shutdown<'_, W> {
    type Output = Result<()>;

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Result<()>> {
        Pin::new(&mut *self.to).poll_shutdown(cx)
    }
}
