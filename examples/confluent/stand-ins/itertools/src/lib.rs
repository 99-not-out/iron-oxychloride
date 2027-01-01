//! What `ambassador` uses of itertools, written for this example:
//! `multiunzip`, of rows that are tuples of two to four, `merge_by` and
//! `partition_result`.

use std::iter::Peekable;

pub trait Itertools: Iterator {
    /// The columns of the rows, each collected by itself.
    fn multiunzip<C>(self) -> C
    where
        Self: Sized,
        C: Columns<Self::Item>,
    {
        let mut columns = C::default();
        self.for_each(|row| columns.add(row));
        columns
    }

    /// The items of both, each in its own order: the next is this one's where
    /// `first` says so of the two that are in front.
    fn merge_by<J, F>(self, other: J, first: F) -> MergeBy<Self, J::IntoIter, F>
    where
        Self: Sized,
        J: IntoIterator<Item = Self::Item>,
        F: FnMut(&Self::Item, &Self::Item) -> bool,
    {
        MergeBy { left: self.peekable(), right: other.into_iter().peekable(), first }
    }

    /// What went well, and what went wrong.
    fn partition_result<A, B, T, E>(self) -> (A, B)
    where
        Self: Iterator<Item = Result<T, E>> + Sized,
        A: Default + Extend<T>,
        B: Default + Extend<E>,
    {
        let (mut well, mut wrong) = (A::default(), B::default());
        for result in self {
            match result {
                Ok(value) => well.extend(Some(value)),
                Err(error) => wrong.extend(Some(error)),
            }
        }
        (well, wrong)
    }
}

impl<I: Iterator> Itertools for I {}

pub struct MergeBy<I: Iterator, J: Iterator, F> {
    left: Peekable<I>,
    right: Peekable<J>,
    first: F,
}

impl<I, J, F> Iterator for MergeBy<I, J, F>
where
    I: Iterator,
    J: Iterator<Item = I::Item>,
    F: FnMut(&I::Item, &I::Item) -> bool,
{
    type Item = I::Item;

    fn next(&mut self) -> Option<I::Item> {
        let left = match (self.left.peek(), self.right.peek()) {
            (Some(left), Some(right)) => (self.first)(left, right),
            (left, _) => left.is_some(),
        };
        if left {
            self.left.next()
        } else {
            self.right.next()
        }
    }
}

/// A tuple of collections, which a row puts one thing into each of.
pub trait Columns<Row>: Default {
    fn add(&mut self, row: Row);
}

macro_rules! columns {
    ($($cell:ident $column:ident $at:tt),+) => {
        impl<$($cell, $column),+> Columns<($($cell,)+)> for ($($column,)+)
        where
            $($column: Default + Extend<$cell>),+
        {
            fn add(&mut self, row: ($($cell,)+)) {
                $(self.$at.extend(Some(row.$at));)+
            }
        }
    };
}

columns!(A AS 0, B BS 1);
columns!(A AS 0, B BS 1, C CS 2);
columns!(A AS 0, B BS 1, C CS 2, D DS 3);
