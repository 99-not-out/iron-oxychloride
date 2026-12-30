// Each function that a length of time, a moment and a process have, called
// as a method, by its path, and as a value.

use std::env;
use std::process::{self, Child, Command, ExitStatus, Output, Stdio};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

fn lengths() {
    let lap = Duration::new(3, 4_005_006);
    println!("{:?} {} {} {} {}", lap, lap.as_secs(), lap.as_millis(), lap.as_micros(), lap.as_nanos());
    println!("{} {} {}", lap.subsec_millis(), lap.subsec_micros(), lap.subsec_nanos());
    println!("{} {} {}", lap.as_secs_f64(), lap.as_secs_f32(), lap.is_zero());
    let short = Duration::from_millis(1500);
    println!("{:?} {:?}", lap.checked_add(short), short.checked_sub(lap));
    println!("{:?} {:?} {:?}", lap.checked_mul(2), lap.checked_div(3), lap.checked_div(0));
    println!("{:?} {:?}", lap.saturating_add(Duration::MAX), short.saturating_sub(lap));
    println!("{:?} {:?} {:?}", lap.mul_f64(0.5), lap.div_f64(2.0), short.abs_diff(lap));
    println!("{:?} {:?}", Duration::from_secs(7), Duration::from_micros(7));
    println!("{:?} {:?}", Duration::from_nanos(7), Duration::ZERO);
    println!("{:?} {:?}", Duration::from_secs_f64(1.25), Duration::from_secs_f32(0.5));
    let all: Vec<Duration> = [1, 2, 3].into_iter().map(Duration::from_secs).collect();
    println!("{:?}", all.iter().map(Duration::as_secs).sum::<u64>());
    println!("{:?}", all.iter().map(|lap| lap.as_millis()).max());
    println!("{:?}", Duration::checked_add(all[0], all[1]).map(|lap| Duration::as_secs_f64(&lap)));
}

fn moments() {
    let start = Instant::now();
    let later = start + Duration::from_secs(5);
    println!("{:?} {:?}", later.duration_since(start), start.saturating_duration_since(later));
    println!("{:?} {:?}", later.checked_duration_since(start), start.checked_duration_since(later));
    println!("{:?}", start.checked_add(Duration::from_secs(5)) == Some(later));
    println!("{:?}", later.checked_sub(Duration::from_secs(5)) == Some(start));
    println!("{}", start.elapsed() < Duration::from_secs(100));
    let day = UNIX_EPOCH + Duration::from_secs(86_400);
    println!("{:?}", day.duration_since(SystemTime::UNIX_EPOCH));
    println!("{:?}", UNIX_EPOCH.duration_since(day).map_err(|error| error.duration()));
    println!("{:?}", day.checked_sub(Duration::from_secs(86_400)) == Some(UNIX_EPOCH));
    println!("{:?}", UNIX_EPOCH.checked_add(Duration::from_secs(86_400)) == Some(day));
    println!("{}", day.elapsed().is_ok() && SystemTime::now().elapsed().is_ok());
    println!("{}", SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_secs() > 1_000_000);
}

fn others() -> std::io::Result<()> {
    let output: Output = Command::new("echo").arg("ebb").args(["and", "flood"]).output()?;
    println!("{} {:?}", output.status.success(), String::from_utf8(output.stdout));
    let mut said = Command::new("sh");
    said.arg("-c").arg("echo $TIDE$MOON; pwd; exit 3");
    said.env("TIDE", "high").envs(vec![("MOON", "full"), ("X", "y")]).env_remove("X");
    said.current_dir("/").stdin(Stdio::null()).stderr(Stdio::inherit());
    println!("{:?}", said.get_program());
    let output = said.output()?;
    println!("{:?} {:?}", output.status.code(), String::from_utf8_lossy(&output.stdout));
    let status: ExitStatus = Command::new("true").status()?;
    println!("{} {:?}", status, ExitStatus::code(&status));
    let mut cat: Child = Command::new("cat")
        .env_clear()
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    {
        use std::io::Write;
        let mut pipe = cat.stdin.take().unwrap();
        pipe.write_all(b"slack")?;
    }
    println!("{}", cat.id() > 0);
    println!("{:?}", cat.wait_with_output()?.stdout.len());
    let mut long = Command::new("sleep").arg("30").spawn()?;
    println!("{:?}", long.try_wait()?);
    long.kill()?;
    println!("{:?}", long.wait()?.success());
    let names = ["true", "false"];
    let ends: Vec<bool> = names
        .iter()
        .map(Command::new)
        .map(|mut command| command.status().map(|status| status.success()).unwrap_or(false))
        .collect();
    println!("{:?}", ends);
    println!("{}", process::id() > 0);
    Ok(())
}

fn around() {
    println!("{}", env::args().count());
    println!("{:?}", env::var("CLRUST_NO_SUCH_THING"));
    unsafe { env::set_var("CLRUST_TIDE", "neap") };
    println!("{:?}", env::var(String::from("CLRUST_TIDE")));
    unsafe { env::remove_var("CLRUST_TIDE") };
    println!("{:?}", env::var("CLRUST_TIDE").is_err());
    println!("{} {}", env::current_dir().is_ok(), env::temp_dir().is_absolute());
}

fn main() {
    lengths();
    moments();
    others().unwrap();
    around();
    process::exit(4);
}
