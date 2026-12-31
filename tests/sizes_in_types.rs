// Structs, enums and aliases with a const parameter, and their impls.
use std::collections::HashMap;
use std::fmt;
use std::ops::{Add, Index, IndexMut, Mul};

#[derive(Debug, Clone, Copy, PartialEq)]
struct Matrix<const R: usize, const C: usize> {
    cells: [[i64; C]; R],
}

type Square<const N: usize> = Matrix<N, N>;

impl<const R: usize, const C: usize> Matrix<R, C> {
    fn zero() -> Self {
        Matrix { cells: [[0; C]; R] }
    }

    fn transposed(&self) -> Matrix<C, R> {
        let mut out = Matrix::<C, R>::zero();
        for r in 0..R {
            for c in 0..C {
                out[(c, r)] = self[(r, c)];
            }
        }
        out
    }

    fn shape(&self) -> (usize, usize) {
        (R, C)
    }
}

impl<const N: usize> Matrix<N, N> {
    fn one() -> Self {
        let mut out = Self::zero();
        for i in 0..N {
            out.cells[i][i] = 1;
        }
        out
    }

    fn trace(&self) -> i64 {
        (0..N).map(|i| self.cells[i][i]).sum()
    }
}

impl Matrix<2, 2> {
    fn determinant(&self) -> i64 {
        let [[a, b], [c, d]] = self.cells;
        a * d - b * c
    }
}

impl<const R: usize, const C: usize> Index<(usize, usize)> for Matrix<R, C> {
    type Output = i64;
    fn index(&self, (r, c): (usize, usize)) -> &i64 {
        &self.cells[r][c]
    }
}

impl<const R: usize, const C: usize> IndexMut<(usize, usize)> for Matrix<R, C> {
    fn index_mut(&mut self, (r, c): (usize, usize)) -> &mut i64 {
        &mut self.cells[r][c]
    }
}

impl<const R: usize, const C: usize> Add for Matrix<R, C> {
    type Output = Self;
    fn add(mut self, other: Self) -> Self {
        for r in 0..R {
            for c in 0..C {
                self[(r, c)] += other[(r, c)];
            }
        }
        self
    }
}

impl<const R: usize, const C: usize, const K: usize> Mul<Matrix<C, K>> for Matrix<R, C> {
    type Output = Matrix<R, K>;
    fn mul(self, other: Matrix<C, K>) -> Matrix<R, K> {
        let mut out = Matrix::zero();
        for r in 0..R {
            for k in 0..K {
                for c in 0..C {
                    out[(r, k)] += self[(r, c)] * other[(c, k)];
                }
            }
        }
        out
    }
}

impl<const R: usize, const C: usize> fmt::Display for Matrix<R, C> {
    fn fmt(&self, f: &mut fmt::Formatter) -> fmt::Result {
        for row in &self.cells {
            let words: Vec<String> = row.iter().map(|n| n.to_string()).collect();
            writeln!(f, "[{}]", words.join(" "))?;
        }
        Ok(())
    }
}

// a buffer that goes round, of a capacity that its type says
#[derive(Debug, Clone)]
struct Ring<T, const CAP: usize> {
    slots: [Option<T>; CAP],
    start: usize,
    len: usize,
}

impl<T: Copy, const CAP: usize> Ring<T, CAP> {
    fn new() -> Self {
        Ring {
            slots: [None; CAP],
            start: 0,
            len: 0,
        }
    }

    fn push(&mut self, item: T) -> Option<T> {
        let at = (self.start + self.len) % CAP;
        if self.len == CAP {
            self.start = (self.start + 1) % CAP;
            self.slots[at].replace(item)
        } else {
            self.len += 1;
            self.slots[at] = Some(item);
            None
        }
    }

    fn iter(&self) -> impl Iterator<Item = T> + '_ {
        (0..self.len).filter_map(move |i| self.slots[(self.start + i) % CAP])
    }

    fn resized<const OTHER: usize>(&self) -> Ring<T, OTHER> {
        let mut out = Ring::new();
        for item in self.iter() {
            out.push(item);
        }
        out
    }
}

impl<T: Copy, const CAP: usize> Default for Ring<T, CAP> {
    fn default() -> Self {
        Self::new()
    }
}

impl<T: Copy, const CAP: usize> From<[T; CAP]> for Ring<T, CAP> {
    fn from(items: [T; CAP]) -> Self {
        Ring {
            slots: items.map(Some),
            start: 0,
            len: CAP,
        }
    }
}

// a default, one that is of no type, and one in the middle of the types
struct Label<const WIDTH: usize = 6>(String);

impl<const WIDTH: usize> fmt::Display for Label<WIDTH> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "|{:>1$}|", self.0, WIDTH)
    }
}

#[derive(Debug, Default, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct Id<const KIND: char>(u32);

#[derive(Debug)]
enum Step<A, const N: usize, B> {
    Many([A; N]),
    One(B),
    Stop,
}

struct Holder<const N: usize> {
    ring: Ring<u8, N>,
    spare: Vec<Ring<u8, 2>>,
    named: HashMap<Id<'k'>, [u8; N]>,
}

fn main() {
    let a = Matrix {
        cells: [[1, 2, 3], [4, 5, 6]],
    };
    println!("{}{:?} {:?}", a, a.shape(), a.transposed().shape());
    let b = a * a.transposed();
    println!("{}{} {}", b, b.trace(), b.determinant());
    println!("{}", b * Square::<2>::one() == b);
    let c: Square<3> = Square::one() + Matrix::one();
    println!("{:?} {}", c, c.trace());

    let mut ring: Ring<u8, 3> = Ring::new();
    for n in 1..=5 {
        if let Some(lost) = ring.push(n) {
            print!("lost {lost} ");
        }
    }
    println!("{:?}", ring.iter().collect::<Vec<_>>());
    let small = ring.resized::<2>();
    println!("{:?} {}", small, ring.resized::<9>().iter().count());
    let from = Ring::from(['a', 'b']);
    println!("{:?} {}", from.slots, from.len);
    println!("{}", Ring::<i8, 4>::default().slots.len());

    println!("{} {}", Label::<4>("ab".into()), Label::<6>("ab".into()));
    let plain: Label = Label("cd".to_string());
    println!("{plain}");

    let (x, y) = (Id::<'x'>(3), Id::<'y'>(3));
    println!("{:?} {:?} {}", x, y, x == Id::default());
    let steps: [Step<u8, 2, &str>; 3] = [Step::Many([1, 2]), Step::One("one"), Step::Stop];
    for step in &steps {
        match step {
            Step::Many([a, b]) => println!("many {}", a + b),
            Step::One(word) => println!("{word}"),
            other => println!("{:?}", other),
        }
    }

    let mut holder = Holder::<4> {
        ring: Ring::from([1, 2, 3, 4]),
        spare: vec![],
        named: HashMap::new(),
    };
    holder.spare.push(Ring::default());
    holder.named.insert(Id(1), [9; 4]);
    println!(
        "{} {} {:?}",
        holder.ring.len,
        holder.spare[0].slots.len(),
        holder.named[&Id(1)]
    );
}
