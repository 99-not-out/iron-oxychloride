// std::sync::mpsc: channels.

use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::time::Duration;

#[lisp = "sender"]
pub struct Sender<T>;
#[lisp = "sync-sender"]
pub struct SyncSender<T>;
#[lisp = "receiver"]
pub struct Receiver<T>;
#[lisp = "send-error"]
pub struct SendError<T>(pub T);
// (Its two variants are not known here: docs/known-gaps.md.)
#[lisp = "try-send-error"]
pub enum TrySendError<T> {}
#[lisp = "recv-error"]
pub struct RecvError;
#[lisp = "try-recv-error"]
pub enum TryRecvError {
    Empty,
    Disconnected,
}
#[lisp = "recv-timeout-error"]
pub enum RecvTimeoutError {
    Timeout,
    Disconnected,
}

impl<T> Sender<T> {
    #[lisp = "channel-send"]
    pub fn send(&self, value: T) -> Result<(), SendError<T>>;
}
impl<T> SyncSender<T> {
    #[lisp = "channel-send"]
    pub fn send(&self, value: T) -> Result<(), SendError<T>>;
    pub fn try_send(&self, value: T) -> Result<(), TrySendError<T>>;
}
impl<T> Receiver<T> {
    #[lisp = "receiver-recv"]
    pub fn recv(&self) -> Result<T, RecvError>;
    #[lisp = "receiver-try-recv"]
    pub fn try_recv(&self) -> Result<T, TryRecvError>;
    #[lisp = "receiver-recv-timeout"]
    pub fn recv_timeout(&self, most: Duration) -> Result<T, RecvTimeoutError>;
    #[lisp = "receiver-iter"]
    pub fn iter(&self) -> impl Iterator<Item = T> + '_;
    pub fn try_iter(&self) -> impl Iterator<Item = T> + '_;
}

whatever!(Debug, Clone whatever Sender);
whatever!(Debug, Clone whatever SyncSender);
whatever!(Debug whatever Receiver);
whatever!(Debug, Display whatever SendError);
whatever!(Debug, Display whatever TrySendError);
lifted!(Clone, Copy, PartialEq, Eq of SendError);
lifted!(Clone, Copy, PartialEq, Eq of TrySendError);
whatever!(Error whatever SendError);
whatever!(Error whatever TrySendError);
implement!(Display, Debug, Clone, Copy, PartialEq, Eq for RecvError, TryRecvError, RecvTimeoutError);
implement!(Error for RecvError, TryRecvError, RecvTimeoutError);

#[lisp = "channel-pair"]
pub fn channel<T>() -> (Sender<T>, Receiver<T>);
#[lisp = "channel-pair"]
pub fn sync_channel<T>(bound: usize) -> (SyncSender<T>, Receiver<T>);

iterators! {
    Iter<'a, T> of T;
    TryIter<'a, T> of T;
    IntoIter<T> of T;
}
