//! What runs the tasks: a queue of those that were woken, the times at which
//! sleepers are to be woken, and the threads that go through both.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::fmt;
use std::future::Future;
use std::io;
use std::panic::{self, AssertUnwindSafe};
use std::pin::{pin, Pin};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::task::{Context, Poll, Wake, Waker};
use std::thread::{self, Thread};
use std::time::Instant;

use crate::task::{Id, Join, JoinError, JoinHandle};

/// How many tasks are run before the one that `block_on` is for has its turn.
const TURNS: usize = 64;

/// When a sleeper is to be woken, and a number that tells it from the others.
pub(crate) type Alarm = (Instant, u64);

#[derive(Default)]
struct State {
    woken: VecDeque<Arc<Task>>,
    /// every task that is not done: what the runtime drops when it is dropped
    tasks: HashMap<Id, Arc<Task>>,
    alarms: BTreeMap<Alarm, Waker>,
    last_alarm: u64,
    closed: bool,
}

pub(crate) struct Shared {
    state: Mutex<State>,
    changed: Condvar,
    /// whether it has threads of its own, and not only the one in `block_on`
    threaded: bool,
}

impl Shared {
    fn state(&self) -> MutexGuard<'_, State> {
        // (no task is run, and nothing is dropped, while this is held)
        self.state.lock().unwrap()
    }

    /// Wakes the sleepers whose time has come, and takes the next task.
    /// `idle` says what to do when there is none: whether to wait for one.
    fn next(&self, mut idle: impl FnMut() -> bool) -> Option<Arc<Task>> {
        let mut state = self.state();
        loop {
            let mut due = Vec::new();
            while let Some(first) = state.alarms.first_entry() {
                if first.key().0 > Instant::now() {
                    break;
                }
                due.push(first.remove());
            }
            if !due.is_empty() {
                drop(state);
                due.into_iter().for_each(Waker::wake);
                state = self.state();
            }
            if state.closed {
                return None;
            }
            if let Some(task) = state.woken.pop_front() {
                return Some(task);
            }
            if !idle() {
                return None;
            }
            let until = state.alarms.keys().next().map(|alarm| alarm.0);
            state = match until {
                None => self.changed.wait(state).unwrap(),
                Some(time) => {
                    let left = time.saturating_duration_since(Instant::now());
                    self.changed.wait_timeout(state, left).unwrap().0
                }
            };
        }
    }

    fn close(&self) {
        let tasks = {
            let mut state = self.state();
            state.closed = true;
            state.woken.clear();
            state.alarms.clear();
            std::mem::take(&mut state.tasks)
        };
        self.changed.notify_all();
        for task in tasks.into_values() {
            task.let_go();
        }
    }

    pub(crate) fn set_alarm(&self, time: Instant, number: Option<u64>, waker: &Waker) -> u64 {
        let mut state = self.state();
        let number = number.unwrap_or_else(|| {
            state.last_alarm += 1;
            state.last_alarm
        });
        let first = state.alarms.keys().next().map_or(true, |alarm| time < alarm.0);
        let before = state.alarms.insert((time, number), waker.clone());
        drop(state);
        drop(before);
        if first {
            self.changed.notify_one();
        }
        number
    }

    pub(crate) fn clear_alarm(&self, alarm: Alarm) {
        let waker = self.state().alarms.remove(&alarm);
        drop(waker);
    }
}

/// Something that was spawned.
pub(crate) struct Task {
    id: Id,
    shared: Arc<Shared>,
    future: Mutex<Option<Pin<Box<dyn Future<Output = ()> + Send>>>>,
    queued: AtomicBool,
    aborted: AtomicBool,
}

impl Task {
    fn run(self: Arc<Self>) {
        self.queued.store(false, Ordering::SeqCst);
        if self.aborted.load(Ordering::SeqCst) {
            return self.let_go();
        }
        let waker = Waker::from(self.clone());
        let mut future = self.future.lock().unwrap();
        let done = match future.as_mut() {
            Some(future) => future.as_mut().poll(&mut Context::from_waker(&waker)).is_ready(),
            None => false,
        };
        drop(future);
        if done {
            self.let_go();
        }
    }

    /// It is done, or never will be: what it holds is dropped.
    fn let_go(&self) {
        let future = self.future.lock().unwrap().take();
        let task = self.shared.state().tasks.remove(&self.id);
        drop(future);
        drop(task);
    }

    pub(crate) fn abort(self: &Arc<Self>) {
        self.aborted.store(true, Ordering::SeqCst);
        self.wake_by_ref();
    }
}

impl Wake for Task {
    fn wake(self: Arc<Self>) {
        self.wake_by_ref();
    }

    fn wake_by_ref(self: &Arc<Self>) {
        if !self.queued.swap(true, Ordering::SeqCst) {
            let mut state = self.shared.state();
            if !state.closed {
                state.woken.push_back(self.clone());
                drop(state);
                self.shared.changed.notify_one();
            }
        }
    }
}

/// What `block_on` is for, which is no task: the thread waits for it.
struct Main {
    shared: Arc<Shared>,
    thread: Thread,
    woken: AtomicBool,
}

impl Wake for Main {
    fn wake(self: Arc<Self>) {
        self.wake_by_ref();
    }

    fn wake_by_ref(self: &Arc<Self>) {
        if self.woken.swap(true, Ordering::SeqCst) {
            return;
        }
        if self.shared.threaded {
            self.thread.unpark();
        } else {
            // (whoever looks at `woken` before it waits has the state)
            drop(self.shared.state());
            self.shared.changed.notify_all();
        }
    }
}

thread_local! {
    static CURRENT: RefCell<Option<Handle>> = const { RefCell::new(None) };
}

/// A way to a runtime, for whoever spawns.
#[derive(Clone)]
pub struct Handle {
    pub(crate) shared: Arc<Shared>,
}

#[derive(Debug)]
pub struct TryCurrentError(());

impl fmt::Display for TryCurrentError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("there is no reactor running, must be called from the context of a Tokio 1.x runtime")
    }
}

impl std::error::Error for TryCurrentError {}

impl fmt::Debug for Handle {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Handle").finish_non_exhaustive()
    }
}

impl Handle {
    #[track_caller]
    pub fn current() -> Handle {
        match Handle::try_current() {
            Ok(handle) => handle,
            Err(none) => panic!("{none}"),
        }
    }

    pub fn try_current() -> Result<Handle, TryCurrentError> {
        CURRENT.with_borrow(|handle| handle.clone()).ok_or(TryCurrentError(()))
    }

    pub fn enter(&self) -> EnterGuard<'_> {
        let before = CURRENT.replace(Some(self.clone()));
        EnterGuard { before, _handle: self }
    }

    pub fn spawn<F>(&self, future: F) -> JoinHandle<F::Output>
    where
        F: Future + Send + 'static,
        F::Output: Send + 'static,
    {
        let join = Arc::new(Join::new());
        let task = {
            let mut state = self.shared.state();
            let task = Arc::new(Task {
                id: join.id,
                shared: self.shared.clone(),
                future: Mutex::new(Some(Box::pin(Spawned { future: Some(Box::pin(future)), join: join.clone() }))),
                queued: AtomicBool::new(false),
                aborted: AtomicBool::new(false),
            });
            if !state.closed {
                state.tasks.insert(task.id, task.clone());
            }
            task
        };
        if self.shared.state().closed {
            task.let_go();
        } else {
            task.wake_by_ref();
        }
        JoinHandle::new(join, Some(task))
    }

    pub fn spawn_blocking<F, R>(&self, work: F) -> JoinHandle<R>
    where
        F: FnOnce() -> R + Send + 'static,
        R: Send + 'static,
    {
        let join = Arc::new(Join::new());
        let (handle, theirs) = (self.clone(), join.clone());
        thread::Builder::new()
            .name("tokio-runtime-worker".to_string())
            .spawn(move || {
                let _inside = handle.enter();
                let result = panic::catch_unwind(AssertUnwindSafe(work));
                theirs.finish(result.map_err(|reason| JoinError::panicked(theirs.id, reason)));
            })
            .expect("OS can't spawn worker thread");
        JoinHandle::new(join, None)
    }

    pub fn block_on<F: Future>(&self, future: F) -> F::Output {
        let _inside = self.enter();
        let main = Arc::new(Main {
            shared: self.shared.clone(),
            thread: thread::current(),
            woken: AtomicBool::new(true),
        });
        let waker = Waker::from(main.clone());
        let mut context = Context::from_waker(&waker);
        let mut future = pin!(future);
        loop {
            if main.woken.swap(false, Ordering::SeqCst) {
                if let Poll::Ready(value) = future.as_mut().poll(&mut context) {
                    return value;
                }
            }
            if self.shared.threaded {
                while !main.woken.load(Ordering::SeqCst) {
                    thread::park();
                }
                continue;
            }
            for _ in 0..TURNS {
                match self.shared.next(|| !main.woken.load(Ordering::SeqCst)) {
                    Some(task) => task.run(),
                    None => break,
                }
            }
        }
    }
}

/// The runtime is the current one until this is dropped.
pub struct EnterGuard<'a> {
    before: Option<Handle>,
    _handle: &'a Handle,
}

impl Drop for EnterGuard<'_> {
    fn drop(&mut self) {
        CURRENT.set(self.before.take());
    }
}

/// The future of a task, which tells the one who waits for it how it went.
struct Spawned<F: Future> {
    future: Option<Pin<Box<F>>>,
    join: Arc<Join<F::Output>>,
}

impl<F: Future> Future for Spawned<F> {
    type Output = ();

    fn poll(mut self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<()> {
        let Some(future) = self.future.as_mut() else {
            return Poll::Ready(());
        };
        let result = match panic::catch_unwind(AssertUnwindSafe(|| future.as_mut().poll(cx))) {
            Ok(Poll::Pending) => return Poll::Pending,
            Ok(Poll::Ready(value)) => Ok(value),
            Err(reason) => Err(JoinError::panicked(self.join.id, reason)),
        };
        // (what it held is gone before anybody is told)
        self.future = None;
        self.join.finish(result);
        Poll::Ready(())
    }
}

impl<F: Future> Drop for Spawned<F> {
    fn drop(&mut self) {
        if self.future.take().is_some() {
            self.join.finish(Err(JoinError::cancelled(self.join.id)));
        }
    }
}

/// Runs tasks, in the thread that is in `block_on` or in threads of its own.
pub struct Runtime {
    handle: Handle,
}

impl fmt::Debug for Runtime {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Runtime").finish_non_exhaustive()
    }
}

impl Runtime {
    pub fn new() -> io::Result<Runtime> {
        Builder::new_multi_thread().enable_all().build()
    }

    pub fn handle(&self) -> &Handle {
        &self.handle
    }

    pub fn enter(&self) -> EnterGuard<'_> {
        self.handle.enter()
    }

    pub fn block_on<F: Future>(&self, future: F) -> F::Output {
        self.handle.block_on(future)
    }

    pub fn spawn<F>(&self, future: F) -> JoinHandle<F::Output>
    where
        F: Future + Send + 'static,
        F::Output: Send + 'static,
    {
        self.handle.spawn(future)
    }

    pub fn spawn_blocking<F, R>(&self, work: F) -> JoinHandle<R>
    where
        F: FnOnce() -> R + Send + 'static,
        R: Send + 'static,
    {
        self.handle.spawn_blocking(work)
    }

    pub fn shutdown_background(self) {}

    pub fn shutdown_timeout(self, _patience: std::time::Duration) {}
}

impl Drop for Runtime {
    fn drop(&mut self) {
        let _inside = self.handle.enter();
        self.handle.shared.close();
    }
}

pub struct Builder {
    threads: usize,
    name: String,
}

impl Builder {
    pub fn new_current_thread() -> Builder {
        Builder { threads: 0, name: String::new() }
    }

    pub fn new_multi_thread() -> Builder {
        let threads = thread::available_parallelism().map_or(1, |n| n.get());
        Builder { threads, name: "tokio-runtime-worker".to_string() }
    }

    pub fn enable_all(&mut self) -> &mut Builder {
        self
    }

    pub fn enable_io(&mut self) -> &mut Builder {
        self
    }

    pub fn enable_time(&mut self) -> &mut Builder {
        self
    }

    pub fn worker_threads(&mut self, threads: usize) -> &mut Builder {
        assert!(threads > 0, "Worker threads cannot be set to 0");
        if self.threads > 0 {
            self.threads = threads;
        }
        self
    }

    pub fn thread_name(&mut self, name: impl Into<String>) -> &mut Builder {
        self.name = name.into();
        self
    }

    pub fn build(&mut self) -> io::Result<Runtime> {
        let shared =
            Arc::new(Shared { state: Mutex::default(), changed: Condvar::new(), threaded: self.threads > 0 });
        let runtime = Runtime { handle: Handle { shared } };
        for _ in 0..self.threads {
            let handle = runtime.handle.clone();
            thread::Builder::new().name(self.name.clone()).spawn(move || {
                let _inside = handle.enter();
                while let Some(task) = handle.shared.next(|| true) {
                    task.run();
                }
            })?;
        }
        Ok(runtime)
    }
}
