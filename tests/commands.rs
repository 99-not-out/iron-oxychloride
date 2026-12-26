// Other programs, started from this one: std::process. What each is given to
// read, where what it writes goes, and how it ended.

use std::collections::HashMap;
use std::env;
use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::process::{self, Child, ChildStdin, ChildStdout, Command, ExitStatus, Output, Stdio};

fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).to_string()
}

fn ended(status: ExitStatus) -> String {
    match status.code() {
        Some(0) => String::from("well"),
        Some(code) => format!("with {code}"),
        None => String::from("by a signal"),
    }
}

// what a program wrote, once it is over
fn heard(command: &mut Command) -> String {
    let out = command.output().unwrap();
    text(&out.stdout)
}

// the pipe is this function's own, and is shut when it is done
fn told(mut pipe: ChildStdin, words: &str) {
    pipe.write_all(words.as_bytes()).unwrap();
}

// a program that answers, kept with both ends of what it is spoken to through
struct Echo {
    to: ChildStdin,
    from: BufReader<ChildStdout>,
}

impl Echo {
    fn ask(&mut self, words: &str) -> String {
        writeln!(self.to, "{words}").unwrap();
        let mut answer = String::new();
        self.from.read_line(&mut answer).unwrap();
        answer.trim_end().to_string()
    }
}

fn main() {
    // run to the end, and all that it wrote kept
    let out = Command::new("echo").arg("lamp lit").arg("at dusk").output().unwrap();
    println!("{:?} {:?} {}", text(&out.stdout), text(&out.stderr), out.status.success());
    println!("{} | {:?} | {:?}", out.status, out.status, out.status.code());

    // what it wrote to its standard error too, and how it chose to end
    let out: Output = Command::new("sh")
        .args(["-c", "echo fog bank >&2; echo horn on; exit 3"])
        .output()
        .unwrap();
    println!("{:?} {:?}", text(&out.stdout), text(&out.stderr));
    println!("{} | {:?} | {} | {}", out.status, out.status, out.status.success(), ended(out.status));

    // a great deal on both, which is read from both at once
    let out = Command::new("sh")
        .args(["-c", "yes fathom | head -n 30000 >&2; yes line | head -n 30000; echo sounded"])
        .output()
        .unwrap();
    println!("{} {} {:?}", out.stdout.len(), out.stderr.len(), text(&out.stdout).lines().last());

    // arguments, of whatever kind will do for one
    let oil = String::from("two casks");
    let wicks = vec![String::from("nine"), String::from("wicks")];
    let mut stores = Command::new("echo");
    stores.arg(&oil).arg(oil.clone()).args(&wicks).args(wicks.iter().rev());
    print!("{}", heard(&mut stores));
    println!("{:?} {:?}", stores, stores.get_program());

    // what the program finds around it: the same as this one, give or take
    env::set_var("CLRUST_TIDE", "on the ebb");
    let mut crier = Command::new("sh");
    crier.arg("-c").arg("echo \"$KEEPER has ${LIGHT-no light}, $CLRUST_TIDE\"");
    crier.env("KEEPER", "Marit").env("LIGHT", String::from("the north light"));
    print!("{}", heard(&mut crier));
    crier.env_remove("LIGHT").env("KEEPER", "Odd");
    print!("{}", heard(&mut crier));
    let relief = vec![("KEEPER", "Signe"), ("LIGHT", "the skerry light")];
    print!("{}", heard(crier.envs(relief)));
    let mut posted = HashMap::new();
    posted.insert(String::from("CLRUST_TIDE"), String::from("at the flood"));
    print!("{}", heard(crier.envs(&posted)));
    let mut bare = Command::new("/bin/sh");
    bare.args(["-c", "echo \"${CLRUST_TIDE:-no tide}, ${KEEPER:-nobody}\""]);
    bare.env_clear().env("KEEPER", "the cat");
    print!("{}", heard(&mut bare));
    println!("{:?}", crier);
    println!("{:?}", bare);
    println!("{:?}", Command::new("ls").env_remove("LIGHT").env("B", "2").env("A", "1").current_dir("/"));

    // where it is started
    let shed = env::temp_dir().join(format!("clrust-commands-{}", process::id()));
    fs::create_dir_all(&shed).unwrap();
    fs::write(shed.join("ledger.txt"), "three ships passed\n").unwrap();
    print!("{}", heard(Command::new("ls").current_dir(&shed)));
    print!("{}", heard(Command::new("cat").arg("ledger.txt").current_dir(&shed)));

    // given something to read through a pipe, and read from through another
    let mut sorter = Command::new("sort")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    {
        let mut pipe = sorter.stdin.take().unwrap();
        for item in ["wick", "oil", "brass polish"] {
            writeln!(pipe, "{item}").unwrap();
        }
    } // the pipe is shut here, and `sort` has all there is
    let mut sorted = String::new();
    sorter.stdout.take().unwrap().read_to_string(&mut sorted).unwrap();
    println!("{:?} {}", sorted, ended(sorter.wait().unwrap()));
    println!("{} {}", sorter.stdin.is_none(), sorter.stderr.is_none());

    // the pipe a value that lasts no longer than its statement
    let shout = Command::new("tr")
        .args(["a-z", "A-Z"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    shout.stdin.unwrap().write_all(b"all ships\nstand off\n").unwrap();
    let mut loud = String::new();
    shout.stdout.unwrap().read_to_string(&mut loud).unwrap();
    print!("{loud}");

    // waited for, with all that it wrote: its pipe is shut first
    let mut copier: Child = Command::new("sh")
        .args(["-c", "cat; echo no more >&2"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    copier.stdin.as_mut().unwrap().write_all(b"copied out\n").unwrap();
    let all = copier.wait_with_output().unwrap();
    println!("{:?} {:?} {}", text(&all.stdout), text(&all.stderr), ended(all.status));

    let again = all.clone();
    println!("{} {:?}", again == all, again);

    // the pipe given away, to a function and then to a box
    let mut keeper = Command::new("cat").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    println!("{:?} {:?}", keeper, keeper.stdin);
    told(keeper.stdin.take().unwrap(), "handed over\n");
    println!("{:?}", text(&keeper.wait_with_output().unwrap().stdout));
    let mut boxed = Command::new("cat").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    let mut sink: Box<dyn Write> = Box::new(boxed.stdin.take().unwrap());
    sink.write_all(b"in a box\n").unwrap();
    drop(sink);
    let mut kept = String::new();
    boxed.stdout.take().unwrap().read_to_string(&mut kept).unwrap();
    println!("{:?} {}", kept, ended(boxed.wait().unwrap()));

    // two at once: shutting the pipe of one ends that one, whatever the other holds
    let mut one = Command::new("cat").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    let mut other = Command::new("cat").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    one.stdin.take().unwrap().write_all(b"the first\n").unwrap();
    println!("{:?}", text(&one.wait_with_output().unwrap().stdout));
    println!("{:?}", other.try_wait().unwrap());
    other.stdin.as_mut().unwrap().write_all(b"the second\n").unwrap();
    println!("{:?}", text(&other.wait_with_output().unwrap().stdout));

    // spoken to and answering, turn about: what is written is there to read at once
    let mut cat = Command::new("cat").stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
    {
        let mut echo = Echo {
            to: cat.stdin.take().unwrap(),
            from: BufReader::new(cat.stdout.take().unwrap()),
        };
        let first = echo.ask("is anyone there");
        let second = echo.ask(&format!("you said {first:?}"));
        println!("{first} | {second}");
    }
    println!("{}", ended(cat.wait().unwrap()));

    // nobody left to read what is written
    let mut gone = Command::new("true").stdin(Stdio::piped()).spawn().unwrap();
    let mut pipe = gone.stdin.take().unwrap();
    println!("{}", ended(gone.wait().unwrap()));
    println!("{:?}", pipe.write_all(b"anyone?").map_err(|e| e.kind()));

    // a line at a time
    let mut teller = Command::new("printf")
        .arg("gull\\ntern\\nauk\\n")
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let birds = BufReader::new(teller.stdout.take().unwrap());
    for (n, bird) in birds.lines().enumerate() {
        print!("{}:{} ", n + 1, bird.unwrap());
    }
    println!("{}", ended(teller.wait().unwrap()));

    // what one writes, another reads
    let mut first = Command::new("printf")
        .arg("skerry\\nholm\\nness\\n")
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let second = Command::new("sort").stdin(first.stdout.take().unwrap()).output().unwrap();
    println!("{:?} {}", text(&second.stdout), ended(first.wait().unwrap()));

    // to a file, and from one
    let page = shed.join("copy.txt");
    let status = Command::new("tr")
        .args(["a-z", "A-Z"])
        .stdin(Stdio::from(File::open(shed.join("ledger.txt")).unwrap()))
        .stdout(File::create(&page).unwrap())
        .status()
        .unwrap();
    println!("{:?} {}", fs::read_to_string(&page).unwrap(), ended(status));

    // left to write where this program writes
    println!("the keeper says:");
    let status = Command::new("echo").arg("all is well").status().unwrap();
    println!("and ends {}", ended(status));
    let mut child = Command::new("echo").arg("the lamp is trimmed").spawn().unwrap();
    println!("{} {}", child.stdout.is_none(), ended(child.wait().unwrap()));
    let unheard = Command::new("echo").arg("nobody hears").stdout(Stdio::null()).status().unwrap();
    let aloud = Command::new("echo").arg("everybody hears").stdout(Stdio::inherit()).output().unwrap();
    println!("{} {:?}", ended(unheard), text(&aloud.stdout));
    print!("a line begun, ");
    Command::new("echo").arg("and a whole one from elsewhere").status().unwrap();
    println!("and ended");

    // nothing to read, unless it is given something
    let out = Command::new("cat").output().unwrap();
    println!("{:?} {}", text(&out.stdout), ended(out.status));

    // one that would not have ended yet
    let mut sleeper = Command::new("sleep").arg("30").spawn().unwrap();
    println!("{} {:?}", sleeper.id() > 0, sleeper.try_wait().unwrap());
    sleeper.kill().unwrap();
    let status = sleeper.wait().unwrap();
    println!("{} | {:?} | {:?} | {}", status, status, status.code(), ended(status));
    println!("{:?} {:?}", sleeper.try_wait().unwrap(), sleeper.kill().is_ok());
    println!("{}", status == sleeper.wait().unwrap());

    // one that there is no starting
    match Command::new("no-such-tool-in-the-lamp-room").arg("x").spawn() {
        Ok(_) => println!("it started"),
        Err(e) => println!("{:?}: {}", e.kind(), e),
    }
    match Command::new(shed.join("ledger.txt")).output() {
        Ok(_) => println!("it started"),
        Err(e) => println!("{:?}: {}", e.kind(), e),
    }
    println!("{:?}", Command::new(shed.join("nothing-here")).status().map_err(|e| e.kind()));

    fs::remove_dir_all(&shed).unwrap();
}
