//! A channel that many send to and one receives from, with room for so many
//! (`channel`) or for any number (`unbounded_channel`).

use std::collections::VecDeque;
use std::fmt;
use std::sync::{Arc, Mutex};
use std::task::{Context, Poll, Waker};

pub mod error {
    use std::fmt;

    /// There is nobody to receive it: here it is again.
    #[derive(Clone, PartialEq, Eq)]
    pub struct SendError<T>(pub T);

    impl<T> fmt::Debug for SendError<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.debug_struct("SendError").finish_non_exhaustive()
        }
    }

    impl<T> fmt::Display for SendError<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str("channel closed")
        }
    }

    impl<T> std::error::Error for SendError<T> {}

    #[derive(Clone, PartialEq, Eq)]
    pub enum TrySendError<T> {
        Full(T),
        Closed(T),
    }

    impl<T> fmt::Debug for TrySendError<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            let said = match self {
                TrySendError::Full(_) => "Full(..)",
                TrySendError::Closed(_) => "Closed(..)",
            };
            said.fmt(f)
        }
    }

    impl<T> std::error::Error for TrySendError<T> {}

    impl<T> fmt::Display for TrySendError<T> {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str(match self {
                TrySendError::Full(_) => "no available capacity",
                TrySendError::Closed(_) => "channel closed",
            })
        }
    }

    #[derive(Debug, Clone, Copy, PartialEq, Eq)]
    pub enum TryRecvError {
        Empty,
        Disconnected,
    }

    impl fmt::Display for TryRecvError {
        fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
            f.write_str(match self {
                TryRecvError::Empty => "receiving on an empty channel",
                TryRecvError::Disconnected => "receiving on a closed channel",
            })
        }
    }

    impl std::error::Error for TryRecvError {}
}

use error::{SendError, TryRecvError, TrySendError};

struct State<T> {
    values: VecDeque<T>,
    senders: usize,
    closed: bool,
    receiver: Option<Waker>,
    waiting_for_room: Vec<Waker>,
}

struct Channel<T> {
    state: Mutex<State<T>>,
    room: usize,
}

impl<T> Channel<T> {
    fn new(room: usize) -> Arc<Channel<T>> {
        let state = State {
            values: VecDeque::new(),
            senders: 1,
            closed: false,
            receiver: None,
            waiting_for_room: Vec::new(),
        };
        Arc::new(Channel { state: Mutex::new(state), room })
    }

    fn try_send(&self, value: T) -> Result<(), TrySendError<T>> {
        let waker = {
            let mut state = self.state.lock().unwrap();
            if state.closed {
                return Err(TrySendError::Closed(value));
            }
            if state.values.len() >= self.room {
                return Err(TrySendError::Full(value));
            }
            state.values.push_back(value);
            state.receiver.take()
        };
        if let Some(waker) = waker {
            waker.wake();
        }
        Ok(())
    }

    fn try_recv(&self) -> Result<T, TryRecvError> {
        let (value, waiting) = {
            let mut state = self.state.lock().unwrap();
            match state.values.pop_front() {
                Some(value) => (value, std::mem::take(&mut state.waiting_for_room)),
                None if state.senders == 0 || state.closed => return Err(TryRecvError::Disconnected),
                None => return Err(TryRecvError::Empty),
            }
        };
        waiting.into_iter().for_each(Waker::wake);
        Ok(value)
    }

    fn poll_recv(&self, cx: &mut Context<'_>) -> Poll<Option<T>> {
        {
            self.state.lock().unwrap().receiver = Some(cx.waker().clone());
        }
        match self.try_recv() {
            Ok(value) => Poll::Ready(Some(value)),
            Err(TryRecvError::Disconnected) => Poll::Ready(None),
            Err(TryRecvError::Empty) => Poll::Pending,
        }
    }

    fn close(&self) {
        let waiting = {
            let mut state = self.state.lock().unwrap();
            state.closed = true;
            std::mem::take(&mut state.waiting_for_room)
        };
        waiting.into_iter().for_each(Waker::wake);
    }

    fn one_more(&self) {
        self.state.lock().unwrap().senders += 1;
    }

    fn one_less(&self) {
        let waker = {
            let mut state = self.state.lock().unwrap();
            state.senders -= 1;
            if state.senders == 0 { state.receiver.take() } else { None }
        };
        if let Some(waker) = waker {
            waker.wake();
        }
    }
}

// What the two kinds of channel have alike.
macro_rules! ends {
    ($sender:ident, $receiver:ident) => {
        pub struct $sender<T> {
            channel: Arc<Channel<T>>,
        }

        pub struct $receiver<T> {
            channel: Arc<Channel<T>>,
        }

        impl<T> $sender<T> {
            pub fn is_closed(&self) -> bool {
                self.channel.state.lock().unwrap().closed
            }

            pub fn same_channel(&self, other: &$sender<T>) -> bool {
                Arc::ptr_eq(&self.channel, &other.channel)
            }
        }

        impl<T> Clone for $sender<T> {
            fn clone(&self) -> $sender<T> {
                self.channel.one_more();
                $sender { channel: self.channel.clone() }
            }
        }

        impl<T> Drop for $sender<T> {
            fn drop(&mut self) {
                self.channel.one_less();
            }
        }

        impl<T> fmt::Debug for $sender<T> {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.debug_struct(stringify!($sender)).finish_non_exhaustive()
            }
        }

        impl<T> $receiver<T> {
            /// The next value, or `None` when there can be no more.
            pub async fn recv(&mut self) -> Option<T> {
                std::future::poll_fn(|cx| self.channel.poll_recv(cx)).await
            }

            pub fn try_recv(&mut self) -> Result<T, TryRecvError> {
                self.channel.try_recv()
            }

            pub fn poll_recv(&mut self, cx: &mut Context<'_>) -> Poll<Option<T>> {
                self.channel.poll_recv(cx)
            }

            pub fn close(&mut self) {
                self.channel.close();
            }

            pub fn len(&self) -> usize {
                self.channel.state.lock().unwrap().values.len()
            }

            pub fn is_empty(&self) -> bool {
                self.len() == 0
            }

            pub fn is_closed(&self) -> bool {
                let state = self.channel.state.lock().unwrap();
                state.closed || state.senders == 0
            }
        }

        impl<T> Drop for $receiver<T> {
            fn drop(&mut self) {
                self.channel.close();
                let values = std::mem::take(&mut self.channel.state.lock().unwrap().values);
                drop(values);
            }
        }

        impl<T> fmt::Debug for $receiver<T> {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.debug_struct(stringify!($receiver)).finish_non_exhaustive()
            }
        }
    };
}

ends!(UnboundedSender, UnboundedReceiver);
ends!(Sender, Receiver);

pub fn unbounded_channel<T>() -> (UnboundedSender<T>, UnboundedReceiver<T>) {
    let channel = Channel::new(usize::MAX);
    (UnboundedSender { channel: channel.clone() }, UnboundedReceiver { channel })
}

#[track_caller]
pub fn channel<T>(room: usize) -> (Sender<T>, Receiver<T>) {
    assert!(room > 0, "mpsc bounded channel requires buffer > 0");
    let channel = Channel::new(room);
    (Sender { channel: channel.clone() }, Receiver { channel })
}

impl<T> UnboundedSender<T> {
    pub fn send(&self, value: T) -> Result<(), SendError<T>> {
        self.channel.try_send(value).map_err(|error| match error {
            TrySendError::Full(value) | TrySendError::Closed(value) => SendError(value),
        })
    }
}

impl<T> Sender<T> {
    pub fn try_send(&self, value: T) -> Result<(), TrySendError<T>> {
        self.channel.try_send(value)
    }

    /// Waits until there is room for it.
    pub async fn send(&self, value: T) -> Result<(), SendError<T>> {
        let mut value = Some(value);
        std::future::poll_fn(|cx| {
            {
                let mut state = self.channel.state.lock().unwrap();
                if !state.closed && state.values.len() >= self.channel.room {
                    state.waiting_for_room.push(cx.waker().clone());
                    return Poll::Pending;
                }
            }
            match self.channel.try_send(value.take().expect("it was not sent yet")) {
                Ok(()) => Poll::Ready(Ok(())),
                Err(TrySendError::Closed(value)) => Poll::Ready(Err(SendError(value))),
                Err(TrySendError::Full(back)) => {
                    // (another was quicker)
                    value = Some(back);
                    cx.waker().wake_by_ref();
                    Poll::Pending
                }
            }
        })
        .await
    }

    pub fn capacity(&self) -> usize {
        self.channel.room - self.channel.state.lock().unwrap().values.len()
    }
}
