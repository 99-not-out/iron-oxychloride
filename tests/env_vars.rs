// std::env::var: what the environment says a variable is, or why it cannot say.
use std::env;
use std::env::VarError;

fn setting(name: &str, fallback: &str) -> String {
    env::var(name).unwrap_or_else(|_| fallback.to_string())
}

fn port() -> Result<u16, Box<dyn std::error::Error>> {
    let text = env::var("CLRUST_TEST_PORT")?;
    Ok(text.trim().parse()?)
}

fn main() {
    // a variable nobody has set
    let missing = env::var("CLRUST_TEST_NO_SUCH_VARIABLE");
    println!("{:?}", missing);
    println!("{}", missing.is_err());
    if let Err(why) = &missing {
        println!("{} / {:?}", why, why);
    }
    println!("{}", missing == Err(VarError::NotPresent));
    match env::var("CLRUST_TEST_NO_SUCH_VARIABLE") {
        Ok(value) => println!("set to {}", value),
        Err(VarError::NotPresent) => println!("not set"),
        Err(VarError::NotUnicode(raw)) => println!("not text: {:?}", raw),
    }
    println!("{}", setting("CLRUST_TEST_NO_SUCH_VARIABLE", "default"));
    println!("{:?}", port().map_err(|e| e.to_string()));

    // one the program sets for itself
    env::set_var("CLRUST_TEST_PORT", " 8080 ");
    println!("{:?}", env::var("CLRUST_TEST_PORT"));
    println!("{:?}", port().map_err(|e| e.to_string()));
    env::set_var("CLRUST_TEST_PORT", "eighty");
    println!("{:?}", port().map_err(|e| e.to_string()));
    let name = String::from("CLRUST_TEST_GREETING");
    env::set_var(&name, "grüß dich");
    println!("{}", setting(&name, "hello"));
    println!("{:?}", env::var(&name).map(|v| v.chars().count()));
    env::set_var(&name, "");
    println!("{:?}", env::var(name.as_str()));

    // and takes away again
    env::remove_var(&name);
    println!("{:?} {}", env::var(&name).ok(), env::var(&name).is_ok());
    env::remove_var(&name);

    // names that no variable can have are simply not there
    println!("{:?} {:?}", env::var(""), env::var("CLRUST\0TEST"));
    env::set_var("CLRUST_TEST_STEM", "whole");
    println!("{:?} {:?}", env::var("CLRUST_TEST_STEM"), env::var("CLRUST_TEST_STEM\0leaf"));
    env::remove_var("CLRUST_TEST_STEM");
    env::set_var("CLRUST_TEST_PAIR", "left=right=centre");
    println!("{:?}", env::var("CLRUST_TEST_PAIR").as_deref());
    env::remove_var("CLRUST_TEST_PAIR");
    println!("{}", env::var("CLRUST_TEST_PAIR").unwrap_or_default().len());
    let retries: u32 = env::var("CLRUST_TEST_PAIR").ok().and_then(|v| v.parse().ok()).unwrap_or(3);
    println!("{}", retries);

    // the error is a value like any other
    let absent = env::var("CLRUST_TEST_PAIR").unwrap_err();
    let again = absent.clone();
    let garbled = VarError::NotUnicode(std::ffi::OsString::from("r\u{e9}sum\u{e9}"));
    println!("{} {}", absent == again, absent == garbled);
    println!("{:?} / {}", garbled, garbled);
    println!("{:#?}", garbled);
    let outcomes: Vec<Result<String, VarError>> = vec![Err(garbled), Err(again), Ok(String::from("set"))];
    println!("{:?}", outcomes);
    let boxed: Box<dyn std::error::Error> = Box::new(absent);
    println!("{}", boxed);

    // one that every process has
    println!("{}", env::var("PATH").map(|p| !p.is_empty()).unwrap_or(false));
    let home: Result<String, VarError> = std::env::var("PATH");
    println!("{}", home.is_ok());
}
