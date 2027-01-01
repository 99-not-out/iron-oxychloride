//! Telling a task that something has happened, and no more.

use std::collections::VecDeque;
use std::future::Future;
use std::pin::Pin;
use std::sync::{Mutex, MutexGuard};
use std::task::{Context, Poll, Waker};

#[derive(Debug, Default)]
struct State {
    /// one was told, and nobody was waiting: whoever comes next need not wait
    permit: bool,
    /// how many times all of them were told
    rounds: u64,
    last_number: u64,
    /// who waits, in the order they came; no waker, if it was not polled yet
    waiting: VecDeque<(u64, Option<Waker>)>,
    /// whom `notify_one` has told, and who has not heard it yet
    told: Vec<u64>,
}

#[derive(Debug, Default)]
pub struct Notify {
    state: Mutex<State>,
}

impl Notify {
    pub const fn const_new() -> Notify {
        Notify {
            state: Mutex::new(State {
                permit: false,
                rounds: 0,
                last_number: 0,
                waiting: VecDeque::new(),
                told: Vec::new(),
            }),
        }
    }

    pub fn new() -> Notify {
        Notify::const_new()
    }

    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap()
    }

    /// Done when this is told of something after now. To be told by
    /// `notify_waiters`, it need not have been polled.
    pub fn notified(&self) -> futures::Notified<'_> {
        futures::Notified { notify: self, round: self.state().rounds, number: None, done: false }
    }

    pub fn notify_one(&self) {
        let waker = {
            let mut state = self.state();
            match state.waiting.pop_front() {
                Some((number, waker)) => {
                    state.told.push(number);
                    waker
                }
                None => {
                    state.permit = true;
                    None
                }
            }
        };
        if let Some(waker) = waker {
            waker.wake();
        }
    }

    pub fn notify_waiters(&self) {
        let waiting = {
            let mut state = self.state();
            state.rounds += 1;
            std::mem::take(&mut state.waiting)
        };
        for waker in waiting.into_iter().filter_map(|(_, waker)| waker) {
            waker.wake();
        }
    }
}

pub mod futures {
    use super::*;

    pub struct Notified<'a> {
        pub(super) notify: &'a Notify,
        pub(super) round: u64,
        pub(super) number: Option<u64>,
        pub(super) done: bool,
    }

    impl Notified<'_> {
        /// Waits from now on, without being polled. True if it need not.
        pub fn enable(self: Pin<&mut Self>) -> bool {
            self.get_mut().look(None)
        }

        fn look(&mut self, waker: Option<&Waker>) -> bool {
            if self.done {
                return true;
            }
            let mut state = self.notify.state();
            self.done = if state.rounds != self.round {
                true
            } else if let Some(number) = self.number {
                match state.told.iter().position(|told| *told == number) {
                    Some(place) => {
                        state.told.swap_remove(place);
                        true
                    }
                    None => {
                        let mine = state.waiting.iter_mut().find(|waiting| waiting.0 == number);
                        if let (Some(mine), Some(waker)) = (mine, waker) {
                            mine.1 = Some(waker.clone());
                        }
                        false
                    }
                }
            } else if state.permit {
                state.permit = false;
                true
            } else {
                state.last_number += 1;
                let number = state.last_number;
                state.waiting.push_back((number, waker.cloned()));
                self.number = Some(number);
                false
            };
            self.done
        }
    }

    impl Future for Notified<'_> {
        type Output = ();

        fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
            if self.get_mut().look(Some(cx.waker())) {
                Poll::Ready(())
            } else {
                Poll::Pending
            }
        }
    }

    impl Drop for Notified<'_> {
        fn drop(&mut self) {
            let Some(number) = self.number else { return };
            let unheard = {
                let mut state = self.notify.state();
                state.waiting.retain(|waiting| waiting.0 != number);
                let told = state.told.len();
                state.told.retain(|told| *told != number);
                !self.done && state.told.len() < told
            };
            // (what it was told and did not hear is for the next one)
            if unheard {
                self.notify.notify_one();
            }
        }
    }
}
