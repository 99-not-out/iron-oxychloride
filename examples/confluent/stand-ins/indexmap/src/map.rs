use crate::table::Table;
use std::borrow::Borrow;
use std::collections::hash_map::RandomState;
use std::fmt;
use std::hash::{BuildHasher, Hash};
use std::mem;
use std::ops::{Index, IndexMut};
use std::slice;
use std::vec;

#[derive(Clone)]
struct Bucket<K, V> {
    hash: u64,
    key: K,
    value: V,
}

#[derive(Clone)]
pub struct IndexMap<K, V, S = RandomState> {
    entries: Vec<Bucket<K, V>>,
    table: Table,
    hasher: S,
}

impl<K, V> IndexMap<K, V> {
    pub fn new() -> Self {
        Self::with_capacity(0)
    }

    pub fn with_capacity(n: usize) -> Self {
        Self::with_capacity_and_hasher(n, RandomState::new())
    }
}

impl<K, V, S> IndexMap<K, V, S> {
    pub fn with_hasher(hasher: S) -> Self {
        Self::with_capacity_and_hasher(0, hasher)
    }

    pub fn with_capacity_and_hasher(n: usize, hasher: S) -> Self {
        IndexMap { entries: Vec::with_capacity(n), table: Table::default(), hasher }
    }

    pub fn len(&self) -> usize {
        self.entries.len()
    }

    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    pub fn clear(&mut self) {
        self.entries.clear();
        self.table.clear();
    }

    pub fn iter(&self) -> Iter<'_, K, V> {
        Iter { buckets: self.entries.iter() }
    }

    pub fn iter_mut(&mut self) -> IterMut<'_, K, V> {
        IterMut { buckets: self.entries.iter_mut() }
    }

    pub fn keys(&self) -> Keys<'_, K, V> {
        Keys { pairs: self.iter() }
    }

    pub fn into_keys(self) -> IntoKeys<K, V> {
        IntoKeys { pairs: self.into_iter() }
    }

    pub fn values(&self) -> Values<'_, K, V> {
        Values { pairs: self.iter() }
    }

    pub fn values_mut(&mut self) -> ValuesMut<'_, K, V> {
        ValuesMut { pairs: self.iter_mut() }
    }

    pub fn into_values(self) -> IntoValues<K, V> {
        IntoValues { pairs: self.into_iter() }
    }

    pub fn get_index(&self, place: usize) -> Option<(&K, &V)> {
        self.entries.get(place).map(|bucket| (&bucket.key, &bucket.value))
    }

    pub fn first(&self) -> Option<(&K, &V)> {
        self.get_index(0)
    }

    pub fn last(&self) -> Option<(&K, &V)> {
        self.entries.last().map(|bucket| (&bucket.key, &bucket.value))
    }

    /// Takes the entry at FROM out, and puts it back where TO is then.
    pub fn move_index(&mut self, from: usize, to: usize) {
        let bucket = self.entries.remove(from);
        self.entries.insert(to, bucket);
        self.note_all();
    }

    pub fn retain(&mut self, mut keep: impl FnMut(&K, &mut V) -> bool) {
        let before = self.len();
        self.entries.retain_mut(|bucket| keep(&bucket.key, &mut bucket.value));
        if self.len() < before {
            self.note_all();
        }
    }

    /// After entries have gone to other places.
    fn note_all(&mut self) {
        self.table.fill(self.entries.iter().map(|bucket| bucket.hash));
    }

    fn push(&mut self, hash: u64, key: K, value: V) -> usize {
        self.entries.push(Bucket { hash, key, value });
        self.table.push(self.entries.iter().map(|bucket| bucket.hash));
        self.entries.len() - 1
    }

    fn take(&mut self, place: usize) -> (usize, K, V) {
        let bucket = self.entries.remove(place);
        self.note_all();
        (place, bucket.key, bucket.value)
    }
}

impl<K: Hash + Eq, V, S: BuildHasher> IndexMap<K, V, S> {
    fn place<Q: Hash + Eq + ?Sized>(&self, hash: u64, key: &Q) -> Option<usize>
    where
        K: Borrow<Q>,
    {
        self.table.find(hash, |place| {
            let bucket = &self.entries[place];
            bucket.hash == hash && bucket.key.borrow() == key
        })
    }

    pub fn get_index_of<Q: Hash + Eq + ?Sized>(&self, key: &Q) -> Option<usize>
    where
        K: Borrow<Q>,
    {
        if self.is_empty() {
            return None;
        }
        self.place(self.hasher.hash_one(key), key)
    }

    pub fn get_full<Q: Hash + Eq + ?Sized>(&self, key: &Q) -> Option<(usize, &K, &V)>
    where
        K: Borrow<Q>,
    {
        let place = self.get_index_of(key)?;
        let bucket = &self.entries[place];
        Some((place, &bucket.key, &bucket.value))
    }

    pub fn get<Q: Hash + Eq + ?Sized>(&self, key: &Q) -> Option<&V>
    where
        K: Borrow<Q>,
    {
        self.get_index_of(key).map(|place| &self.entries[place].value)
    }

    pub fn get_mut<Q: Hash + Eq + ?Sized>(&mut self, key: &Q) -> Option<&mut V>
    where
        K: Borrow<Q>,
    {
        self.get_index_of(key).map(|place| &mut self.entries[place].value)
    }

    pub fn contains_key<Q: Hash + Eq + ?Sized>(&self, key: &Q) -> bool
    where
        K: Borrow<Q>,
    {
        self.get_index_of(key).is_some()
    }

    /// Where KEY is now, and what it had before. One that was there already
    /// keeps its place.
    pub fn insert_full(&mut self, key: K, value: V) -> (usize, Option<V>) {
        let hash = self.hasher.hash_one(&key);
        match self.place(hash, &key) {
            Some(place) => (place, Some(mem::replace(&mut self.entries[place].value, value))),
            None => (self.push(hash, key, value), None),
        }
    }

    pub fn insert(&mut self, key: K, value: V) -> Option<V> {
        self.insert_full(key, value).1
    }

    /// Takes KEY out, and what comes after it moves up.
    pub fn shift_remove<Q: Hash + Eq + ?Sized>(&mut self, key: &Q) -> Option<V>
    where
        K: Borrow<Q>,
    {
        self.shift_remove_full(key).map(|(_, _, value)| value)
    }

    pub fn shift_remove_full<Q: Hash + Eq + ?Sized>(&mut self, key: &Q) -> Option<(usize, K, V)>
    where
        K: Borrow<Q>,
    {
        let place = self.get_index_of(key)?;
        Some(self.take(place))
    }

    pub fn entry(&mut self, key: K) -> Entry<'_, K, V, S> {
        let hash = self.hasher.hash_one(&key);
        match self.place(hash, &key) {
            Some(place) => Entry::Occupied(OccupiedEntry { map: self, place }),
            None => Entry::Vacant(VacantEntry { map: self, hash, key }),
        }
    }
}

pub enum Entry<'a, K, V, S = RandomState> {
    Occupied(OccupiedEntry<'a, K, V, S>),
    Vacant(VacantEntry<'a, K, V, S>),
}

pub struct OccupiedEntry<'a, K, V, S = RandomState> {
    map: &'a mut IndexMap<K, V, S>,
    place: usize,
}

pub struct VacantEntry<'a, K, V, S = RandomState> {
    map: &'a mut IndexMap<K, V, S>,
    hash: u64,
    key: K,
}

impl<'a, K, V, S> Entry<'a, K, V, S> {
    pub fn or_insert_with(self, make: impl FnOnce() -> V) -> &'a mut V {
        match self {
            Entry::Occupied(entry) => entry.into_mut(),
            Entry::Vacant(entry) => entry.insert(make()),
        }
    }

    pub fn or_insert(self, value: V) -> &'a mut V {
        self.or_insert_with(|| value)
    }

    pub fn or_default(self) -> &'a mut V
    where
        V: Default,
    {
        self.or_insert_with(V::default)
    }

    pub fn and_modify(mut self, change: impl FnOnce(&mut V)) -> Self {
        if let Entry::Occupied(entry) = &mut self {
            change(entry.get_mut());
        }
        self
    }
}

impl<'a, K, V, S> OccupiedEntry<'a, K, V, S> {
    pub fn key(&self) -> &K {
        &self.map.entries[self.place].key
    }

    pub fn get(&self) -> &V {
        &self.map.entries[self.place].value
    }

    pub fn get_mut(&mut self) -> &mut V {
        &mut self.map.entries[self.place].value
    }

    pub fn into_mut(self) -> &'a mut V {
        &mut self.map.entries[self.place].value
    }

    pub fn insert(&mut self, value: V) -> V {
        mem::replace(self.get_mut(), value)
    }

    pub fn shift_remove(self) -> V {
        self.map.take(self.place).2
    }
}

impl<'a, K, V, S> VacantEntry<'a, K, V, S> {
    pub fn key(&self) -> &K {
        &self.key
    }

    pub fn insert(self, value: V) -> &'a mut V {
        let place = self.map.push(self.hash, self.key, value);
        &mut self.map.entries[place].value
    }
}

/// An iterator that goes by another: what it is, what it gives, and how that
/// is made of what the other gives.
macro_rules! goes_by {
    ($name:ident<$($p:tt),*>, $field:ident: $inner:ty, $item:ty, $make:expr) => {
        pub struct $name<$($p),*> {
            $field: $inner,
        }

        impl<$($p),*> Iterator for $name<$($p),*> {
            type Item = $item;

            fn next(&mut self) -> Option<$item> {
                self.$field.next().map($make)
            }

            fn size_hint(&self) -> (usize, Option<usize>) {
                self.$field.size_hint()
            }
        }

        impl<$($p),*> DoubleEndedIterator for $name<$($p),*> {
            fn next_back(&mut self) -> Option<$item> {
                self.$field.next_back().map($make)
            }
        }

        impl<$($p),*> ExactSizeIterator for $name<$($p),*> {}
    };
}

goes_by!(Iter<'a, K, V>, buckets: slice::Iter<'a, Bucket<K, V>>, (&'a K, &'a V),
         |bucket| (&bucket.key, &bucket.value));
goes_by!(IterMut<'a, K, V>, buckets: slice::IterMut<'a, Bucket<K, V>>, (&'a K, &'a mut V),
         |bucket| (&bucket.key, &mut bucket.value));
goes_by!(IntoIter<K, V>, buckets: vec::IntoIter<Bucket<K, V>>, (K, V),
         |bucket| (bucket.key, bucket.value));
goes_by!(Keys<'a, K, V>, pairs: Iter<'a, K, V>, &'a K, |(key, _)| key);
goes_by!(Values<'a, K, V>, pairs: Iter<'a, K, V>, &'a V, |(_, value)| value);
goes_by!(ValuesMut<'a, K, V>, pairs: IterMut<'a, K, V>, &'a mut V, |(_, value)| value);
goes_by!(IntoKeys<K, V>, pairs: IntoIter<K, V>, K, |(key, _)| key);
goes_by!(IntoValues<K, V>, pairs: IntoIter<K, V>, V, |(_, value)| value);

impl<'a, K, V> Clone for Iter<'a, K, V> {
    fn clone(&self) -> Self {
        Iter { buckets: self.buckets.clone() }
    }
}

impl<'a, K, V> Clone for Keys<'a, K, V> {
    fn clone(&self) -> Self {
        Keys { pairs: self.pairs.clone() }
    }
}

impl<'a, K, V> Clone for Values<'a, K, V> {
    fn clone(&self) -> Self {
        Values { pairs: self.pairs.clone() }
    }
}

impl<K, V, S> IntoIterator for IndexMap<K, V, S> {
    type Item = (K, V);
    type IntoIter = IntoIter<K, V>;

    fn into_iter(self) -> IntoIter<K, V> {
        IntoIter { buckets: self.entries.into_iter() }
    }
}

impl<'a, K, V, S> IntoIterator for &'a IndexMap<K, V, S> {
    type Item = (&'a K, &'a V);
    type IntoIter = Iter<'a, K, V>;

    fn into_iter(self) -> Iter<'a, K, V> {
        self.iter()
    }
}

impl<'a, K, V, S> IntoIterator for &'a mut IndexMap<K, V, S> {
    type Item = (&'a K, &'a mut V);
    type IntoIter = IterMut<'a, K, V>;

    fn into_iter(self) -> IterMut<'a, K, V> {
        self.iter_mut()
    }
}

impl<K: Hash + Eq, V, S: BuildHasher> Extend<(K, V)> for IndexMap<K, V, S> {
    fn extend<I: IntoIterator<Item = (K, V)>>(&mut self, pairs: I) {
        for (key, value) in pairs {
            self.insert(key, value);
        }
    }
}

impl<K: Hash + Eq, V, S: BuildHasher + Default> FromIterator<(K, V)> for IndexMap<K, V, S> {
    fn from_iter<I: IntoIterator<Item = (K, V)>>(pairs: I) -> Self {
        let mut map = Self::default();
        map.extend(pairs);
        map
    }
}

impl<K: Hash + Eq, V, const N: usize> From<[(K, V); N]> for IndexMap<K, V> {
    fn from(pairs: [(K, V); N]) -> Self {
        pairs.into_iter().collect()
    }
}

impl<K, V, S: Default> Default for IndexMap<K, V, S> {
    fn default() -> Self {
        Self::with_hasher(S::default())
    }
}

/// (in whatever order they are)
impl<K: Hash + Eq, V: PartialEq, S: BuildHasher> PartialEq for IndexMap<K, V, S> {
    fn eq(&self, other: &Self) -> bool {
        self.len() == other.len() && self.iter().all(|(key, value)| other.get(key) == Some(value))
    }
}

impl<K: Hash + Eq, V: Eq, S: BuildHasher> Eq for IndexMap<K, V, S> {}

impl<K: fmt::Debug, V: fmt::Debug, S> fmt::Debug for IndexMap<K, V, S> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_map().entries(self.iter()).finish()
    }
}

impl<K: Hash + Eq + Borrow<Q>, V, S: BuildHasher, Q: Hash + Eq + ?Sized> Index<&Q> for IndexMap<K, V, S> {
    type Output = V;

    fn index(&self, key: &Q) -> &V {
        self.get(key).expect("no entry found for key")
    }
}

impl<K: Hash + Eq + Borrow<Q>, V, S: BuildHasher, Q: Hash + Eq + ?Sized> IndexMut<&Q> for IndexMap<K, V, S> {
    fn index_mut(&mut self, key: &Q) -> &mut V {
        self.get_mut(key).expect("no entry found for key")
    }
}
