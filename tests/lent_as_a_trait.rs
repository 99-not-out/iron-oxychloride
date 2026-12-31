//! A function may say of what it lends only which trait it has:
//! `-> &impl Index<usize, Output = String>`.

use std::fmt::{Debug, Display};
use std::ops::{Add, Index, IndexMut};

struct Shelf {
    rows: Vec<String>,
    marks: [u8; 3],
    left: Grid,
}

struct Grid {
    cells: Vec<i32>,
    wide: usize,
}

impl Index<(usize, usize)> for Grid {
    type Output = i32;
    fn index(&self, (row, column): (usize, usize)) -> &i32 {
        &self.cells[row * self.wide + column]
    }
}

impl IndexMut<(usize, usize)> for Grid {
    fn index_mut(&mut self, (row, column): (usize, usize)) -> &mut i32 {
        &mut self.cells[row * self.wide + column]
    }
}

impl Shelf {
    fn rows(&self) -> &impl Index<usize, Output = String> {
        &self.rows
    }
    fn grid(&self) -> &impl Index<(usize, usize), Output = i32> {
        &self.left
    }
    fn grid_mut(&mut self) -> &mut (impl IndexMut<(usize, usize), Output = i32> + use<>) {
        &mut self.left
    }
    fn first(&self) -> &impl Display {
        &self.marks[0]
    }
    fn boxed(&self) -> Box<impl Debug> {
        Box::new(self.marks)
    }
    fn maybe(&self) -> Option<impl Display + '_> {
        Some(&self.rows[0])
    }
}

fn plus(n: i32) -> impl Add<i32, Output = i32> {
    n * 10
}

fn longest<'a>(names: &'a impl Index<usize, Output = String>, of: usize) -> &'a str {
    (0..of)
        .map(|at| names[at].as_str())
        .max_by_key(|name| name.len())
        .unwrap_or("")
}

fn main() {
    let mut shelf = Shelf {
        rows: vec!["tar".into(), "oakum".into()],
        marks: [9, 8, 7],
        left: Grid {
            cells: (0..6).collect(),
            wide: 3,
        },
    };
    println!("{} {}", shelf.rows()[1], shelf.rows()[0].len());
    println!("{} {}", shelf.grid()[(1, 2)], shelf.first());
    shelf.grid_mut()[(0, 1)] += 40;
    println!("{:?}", shelf.left.cells);
    println!("{:?} {}", shelf.boxed(), shelf.maybe().unwrap());
    println!("{}", plus(4) + 2);
    println!("{}", longest(shelf.rows(), 2));
}
