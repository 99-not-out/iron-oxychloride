// std::process: other programs.

use crate::ffi::OsStr;
use crate::fmt::{Debug, Display};
use crate::fs::File;
use crate::io::{self, Read, Write};
use crate::path::Path;

#[lisp = "command"]
pub struct Command;
#[lisp = "stdio"]
pub struct Stdio;
#[lisp = "process-child"]
pub struct Child {
    pub stdin: Option<ChildStdin>,
    pub stdout: Option<ChildStdout>,
    pub stderr: Option<ChildStderr>,
}
#[lisp = "child-stdin"]
pub struct ChildStdin;
#[lisp = "child-stdout"]
pub struct ChildStdout;
#[lisp = "child-stderr"]
pub struct ChildStderr;
#[lisp = "exit-status"]
pub struct ExitStatus;
#[lisp = "process-output"]
pub struct Output {
    pub status: ExitStatus,
    pub stdout: Vec<u8>,
    pub stderr: Vec<u8>,
}

impl Command {
    #[lisp = "new-command"]
    pub fn new<S: AsRef<OsStr>>(program: S) -> Command;
    // each gives the Command back, to say more of
    #[lisp = "command-arg"]
    pub fn arg<S: AsRef<OsStr>>(&mut self, arg: S) -> &mut Command;
    #[lisp = "command-args-from"]
    pub fn args<I, S>(&mut self, args: I) -> &mut Command
    where
        I: IntoIterator<Item = S>,
        S: AsRef<OsStr>;
    #[lisp = "command-set-env"]
    pub fn env<K: AsRef<OsStr>, V: AsRef<OsStr>>(&mut self, name: K, value: V) -> &mut Command;
    #[lisp = "command-envs-from"]
    pub fn envs<I, K, V>(&mut self, pairs: I) -> &mut Command
    where
        I: IntoIterator<Item = (K, V)>,
        K: AsRef<OsStr>,
        V: AsRef<OsStr>;
    pub fn env_remove<K: AsRef<OsStr>>(&mut self, name: K) -> &mut Command;
    #[lisp = "command-env-clear"]
    pub fn env_clear(&mut self) -> &mut Command;
    pub fn current_dir<P: AsRef<Path>>(&mut self, dir: P) -> &mut Command;
    pub fn stdin(&mut self, from: impl Into<Stdio>) -> &mut Command;
    pub fn stdout(&mut self, to: impl Into<Stdio>) -> &mut Command;
    pub fn stderr(&mut self, to: impl Into<Stdio>) -> &mut Command;
    #[lisp = "command-spawn"]
    pub fn spawn(&mut self) -> io::Result<Child>;
    #[lisp = "command-output"]
    pub fn output(&mut self) -> io::Result<Output>;
    #[lisp = "command-status"]
    pub fn status(&mut self) -> io::Result<ExitStatus>;
    pub fn get_program(&self) -> &OsStr;
    #[lisp = "command-args-told"]
    pub fn get_args(&self) -> CommandArgs<'_>;
    #[lisp = "command-envs-told"]
    pub fn get_envs(&self) -> CommandEnvs<'_>;
    #[lisp = "command-dir-told"]
    pub fn get_current_dir(&self) -> Option<&Path>;
}
impl Stdio {
    pub fn piped() -> Stdio;
    pub fn null() -> Stdio;
    pub fn inherit() -> Stdio;
}
impl Child {
    #[lisp = "child-wait"]
    pub fn wait(&mut self) -> io::Result<ExitStatus>;
    #[lisp = "child-try-wait"]
    pub fn try_wait(&mut self) -> io::Result<Option<ExitStatus>>;
    #[lisp = "child-kill"]
    pub fn kill(&mut self) -> io::Result<()>;
    #[lisp = "child-id"]
    pub fn id(&self) -> u32;
    #[lisp = "child-wait-with-output"]
    pub fn wait_with_output(self) -> io::Result<Output>;
}
impl ExitStatus {
    pub fn success(&self) -> bool;
    #[lisp = "exit-status-code"]
    pub fn code(&self) -> Option<i32>;
}

implement!(Debug for Command, Stdio, Child, ChildStdin, ChildStdout, ChildStderr);
implement!(Display, Debug, Clone, Copy, Default, PartialEq, Eq for ExitStatus);
implement!(Debug, Clone, PartialEq, Eq for Output);
implement!(Read for ChildStdout, ChildStderr);
implement!(Write for ChildStdin);

// What a child process reads and writes: a file, or the pipe of another.
impl From<File> for Stdio {}
impl From<ChildStdin> for Stdio {}
impl From<ChildStdout> for Stdio {}
impl From<ChildStderr> for Stdio {}
impl From<io::PipeReader> for Stdio {}
impl From<io::PipeWriter> for Stdio {}

#[lisp = "process-exit"]
pub fn exit(code: i32) -> !;
pub fn id() -> u32;

#[lisp = "process-abort"]
pub fn abort() -> !;

// What `main` may give: the status that the program leaves with.
#[lisp = "exit-code"]
pub struct ExitCode;
impl ExitCode {
    pub const SUCCESS: ExitCode;
    pub const FAILURE: ExitCode;
}
implement!(Debug, Clone, Copy, Default, PartialEq for ExitCode);
impl From<u8> for ExitCode {}

iterators! {
    CommandArgs<'a> of &'a OsStr;
    CommandEnvs<'a> of (&'a OsStr, Option<&'a OsStr>);
}

unsupported! { trait Termination; }
