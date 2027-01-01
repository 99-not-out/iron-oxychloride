// What a `use` of the standard library may bring in without the program
// making anything of it: a module that this compiler has nothing of, a trait
// that it has nothing of, a macro, the prelude of an edition, and the
// prelude of std::io, which is made use of.

#![allow(unused_imports)]

use std::arch::asm;
use std::fmt::{Binary, LowerHex};
use std::io::prelude::*;
use std::net::{self, TcpStream};
use std::num::IntErrorKind;
use std::prelude::rust_2015::*;
use std::prelude::rust_2018::*;
use std::prelude::rust_2021::*;
use std::prelude::rust_2024::*;
use std::prelude::v1::*;
use std::thread_local;
use std::{future::Future, pin::Pin, task::Poll};

mod ledger {
    use core::prelude::rust_2018::*;
    use std::io::prelude::Write;

    pub fn tallied(marks: &[u8]) -> Vec<u8> {
        let mut page = Vec::new();
        for mark in marks {
            write!(page, "{mark};").unwrap();
        }
        page
    }
}

thread_local! {
    static TURNS: std::cell::Cell<u32> = std::cell::Cell::new(0);
}

fn spoken(mut from: impl BufRead) -> Vec<String> {
    let mut lines = Vec::new();
    let mut line = String::new();
    while from.read_line(&mut line).unwrap() > 0 {
        lines.push(line.trim_end().to_string());
        line.clear();
    }
    lines
}

fn poured(mut from: impl Read) -> usize {
    let mut all = Vec::new();
    from.read_to_end(&mut all).unwrap()
}

fn main() {
    let mut page: Vec<u8> = Vec::new();
    page.write_all(b"oak\nelm\n").unwrap();
    page.flush().unwrap();
    println!("{:?}", spoken(&page[..]));
    println!("{}", poured(&page[..]));
    println!("{:?}", String::from_utf8(ledger::tallied(&[3, 5, 8])));
    TURNS.with(|turns| turns.set(turns.get() + 2));
    println!("{}", TURNS.with(|turns| turns.get()));
    let kept: Option<u8> = Some(4).filter(|n| n % 2 == 0);
    println!("{kept:?}");
}
