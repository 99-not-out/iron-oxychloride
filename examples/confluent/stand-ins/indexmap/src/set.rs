use crate::map::{self, IndexMap};
use std::borrow::Borrow;
use std::collections::hash_map::RandomState;
use std::fmt;
use std::hash::{BuildHasher, Hash};

pub type Iter<'a, T> = map::Keys<'a, T, ()>;
pub type IntoIter<T> = map::IntoKeys<T, ()>;

#[derive(Clone)]
pub struct IndexSet<T, S = RandomState> {
    map: IndexMap<T, (), S>,
}

impl<T> IndexSet<T> {
    pub fn new() -> Self {
        IndexSet { map: IndexMap::new() }
    }

    pub fn with_capacity(n: usize) -> Self {
        IndexSet { map: IndexMap::with_capacity(n) }
    }
}

impl<T, S> IndexSet<T, S> {
    pub fn with_hasher(hasher: S) -> Self {
        IndexSet { map: IndexMap::with_hasher(hasher) }
    }

    pub fn len(&self) -> usize {
        self.map.len()
    }

    pub fn is_empty(&self) -> bool {
        self.map.is_empty()
    }

    pub fn clear(&mut self) {
        self.map.clear();
    }

    pub fn iter(&self) -> Iter<'_, T> {
        self.map.keys()
    }

    pub fn first(&self) -> Option<&T> {
        self.map.first().map(|(value, _)| value)
    }

    pub fn last(&self) -> Option<&T> {
        self.map.last().map(|(value, _)| value)
    }

    pub fn get_index(&self, place: usize) -> Option<&T> {
        self.map.get_index(place).map(|(value, _)| value)
    }

    pub fn retain(&mut self, mut keep: impl FnMut(&T) -> bool) {
        self.map.retain(|value, _| keep(value));
    }
}

impl<T: Hash + Eq, S: BuildHasher> IndexSet<T, S> {
    /// True if VALUE was not there yet.
    pub fn insert(&mut self, value: T) -> bool {
        self.map.insert(value, ()).is_none()
    }

    pub fn contains<Q: Hash + Eq + ?Sized>(&self, value: &Q) -> bool
    where
        T: Borrow<Q>,
    {
        self.map.contains_key(value)
    }

    pub fn get_index_of<Q: Hash + Eq + ?Sized>(&self, value: &Q) -> Option<usize>
    where
        T: Borrow<Q>,
    {
        self.map.get_index_of(value)
    }

    pub fn shift_remove<Q: Hash + Eq + ?Sized>(&mut self, value: &Q) -> bool
    where
        T: Borrow<Q>,
    {
        self.map.shift_remove(value).is_some()
    }
}

impl<T, S> IntoIterator for IndexSet<T, S> {
    type Item = T;
    type IntoIter = IntoIter<T>;

    fn into_iter(self) -> IntoIter<T> {
        self.map.into_keys()
    }
}

impl<'a, T, S> IntoIterator for &'a IndexSet<T, S> {
    type Item = &'a T;
    type IntoIter = Iter<'a, T>;

    fn into_iter(self) -> Iter<'a, T> {
        self.iter()
    }
}

impl<T: Hash + Eq, S: BuildHasher> Extend<T> for IndexSet<T, S> {
    fn extend<I: IntoIterator<Item = T>>(&mut self, values: I) {
        for value in values {
            self.insert(value);
        }
    }
}

impl<T: Hash + Eq, S: BuildHasher + Default> FromIterator<T> for IndexSet<T, S> {
    fn from_iter<I: IntoIterator<Item = T>>(values: I) -> Self {
        let mut set = Self::default();
        set.extend(values);
        set
    }
}

impl<T: Hash + Eq, const N: usize> From<[T; N]> for IndexSet<T> {
    fn from(values: [T; N]) -> Self {
        values.into_iter().collect()
    }
}

impl<T, S: Default> Default for IndexSet<T, S> {
    fn default() -> Self {
        Self::with_hasher(S::default())
    }
}

/// (in whatever order they are)
impl<T: Hash + Eq, S: BuildHasher> PartialEq for IndexSet<T, S> {
    fn eq(&self, other: &Self) -> bool {
        self.map == other.map
    }
}

impl<T: Hash + Eq, S: BuildHasher> Eq for IndexSet<T, S> {}

impl<T: fmt::Debug, S> fmt::Debug for IndexSet<T, S> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_set().entries(self.iter()).finish()
    }
}
