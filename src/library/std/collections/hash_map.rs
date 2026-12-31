// std::collections::hash_map

use crate::borrow::Borrow;
use crate::collections::TryReserveError;
use crate::fmt::Debug;
use crate::hash::{BuildHasher, Hash};
use crate::ops::Index;

// (these were in this module first, and still are)
pub use crate::hash::{DefaultHasher, RandomState};

#[lisp = "hash-map"]
pub struct HashMap<K, V, S = RandomState>;

impl<K, V> HashMap<K, V> {
    pub fn new() -> HashMap<K, V>;
    pub fn with_capacity(most: usize) -> HashMap<K, V>;
}

// What asks nothing of the keys,
impl<K, V, S> HashMap<K, V, S> {
    pub fn with_hasher(builder: S) -> HashMap<K, V, S>;
    pub fn with_capacity_and_hasher(most: usize, builder: S) -> HashMap<K, V, S>;
    pub fn hasher(&self) -> &S;

    pub fn len(&self) -> usize;
    pub fn is_empty(&self) -> bool;
    #[lisp = "hash-map-iter"]
    pub fn iter(&self) -> impl Iterator<Item = (&K, &V)>;
    pub fn iter_mut(&mut self) -> impl Iterator<Item = (&K, &mut V)>;
    #[lisp = "hash-map-keys"]
    pub fn keys(&self) -> impl Iterator<Item = &K>;
    #[lisp = "hash-map-values"]
    pub fn values(&self) -> impl Iterator<Item = &V>;
    pub fn values_mut(&mut self) -> impl Iterator<Item = &mut V>;
    #[lisp = "hash-map-keys"]
    pub fn into_keys(self) -> impl Iterator<Item = K>;
    #[lisp = "hash-map-values"]
    pub fn into_values(self) -> impl Iterator<Item = V>;
    #[lisp = "hash-map-drain"]
    pub fn drain(&mut self) -> impl Iterator<Item = (K, V)> + '_;
    pub fn retain<F: FnMut(&K, &mut V) -> bool>(&mut self, keep: F);
    pub fn clear(&mut self);
}

// and what finds a key by its hash.
impl<K: Eq + Hash, V, S: BuildHasher> HashMap<K, V, S> {
    pub fn insert(&mut self, key: K, value: V) -> Option<V>;
    #[lisp = "make-map-entry"]
    pub fn entry(&mut self, key: K) -> Entry<'_, K, V>;

    // (by a reference to whatever a key lends itself as)
    #[lisp = "hash-map-get"]
    pub fn get<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> Option<&V>
    where
        K: Borrow<Q>;
    pub fn get_mut<Q: Eq + Hash + ?Sized>(&mut self, key: &Q) -> Option<&mut V>
    where
        K: Borrow<Q>;
    #[lisp = "hash-map-get-key-value"]
    pub fn get_key_value<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> Option<(&K, &V)>
    where
        K: Borrow<Q>;
    #[lisp = "hash-map-contains-key"]
    pub fn contains_key<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> bool
    where
        K: Borrow<Q>;
    pub fn remove<Q: Eq + Hash + ?Sized>(&mut self, key: &Q) -> Option<V>
    where
        K: Borrow<Q>;
    #[lisp = "hash-map-remove-entry"]
    pub fn remove_entry<Q: Eq + Hash + ?Sized>(&mut self, key: &Q) -> Option<(K, V)>
    where
        K: Borrow<Q>;

    pub fn reserve(&mut self, more: usize);
    pub fn try_reserve(&mut self, more: usize) -> Result<(), TryReserveError>;
    pub fn shrink_to_fit(&mut self);
    pub fn shrink_to(&mut self, least: usize);
    pub fn get_disjoint_mut<Q: Eq + Hash + ?Sized, const N: usize>(&mut self, wanted: [&Q; N])
        -> [Option<&mut V>; N]
    where
        K: Borrow<Q>;
}
impl<K, V, S> HashMap<K, V, S> {
    #[lisp = "table-capacity"]
    pub fn capacity(&self) -> usize;
    pub fn extract_if<F: FnMut(&K, &mut V) -> bool>(&mut self, passes: F) -> ExtractIf<'_, K, V, F>;
}

// What `entry` gives: a place in a map for a key. A program may ask
// whether something is there by matching it, and has the place in hand then.
// At run time all three are the one thing, a MAP-ENTRY (rt-hash.lisp).
#[records = "entry"]
pub enum Entry<'a, K: 'a, V: 'a> {
    Vacant(VacantEntry<'a, K, V>),
    Occupied(OccupiedEntry<'a, K, V>),
}
#[lisp = "occupied-entry"]
pub struct OccupiedEntry<'a, K, V>;
#[lisp = "vacant-entry"]
pub struct VacantEntry<'a, K, V>;

impl<'a, K, V> Entry<'a, K, V> {
    pub fn or_insert(self, value: V) -> &'a mut V;
    pub fn or_insert_with<F: FnOnce() -> V>(self, make: F) -> &'a mut V;
    pub fn or_insert_with_key<F: FnOnce(&K) -> V>(self, make: F) -> &'a mut V;
    pub fn and_modify<F: FnOnce(&mut V)>(self, change: F) -> Entry<'a, K, V>;
    #[lisp = "entry-key"]
    pub fn key(&self) -> &K;
    pub fn insert_entry(self, value: V) -> OccupiedEntry<'a, K, V>;
}

impl<'a, K, V> OccupiedEntry<'a, K, V> {
    #[lisp = "entry-key"]
    pub fn key(&self) -> &K;
    pub fn get(&self) -> &V;
    pub fn get_mut(&mut self) -> &mut V;
    pub fn into_mut(self) -> &'a mut V;
    #[lisp = "entry-replace"]
    pub fn insert(&mut self, value: V) -> V;
    #[lisp = "entry-remove"]
    pub fn remove(self) -> V;
    #[lisp = "entry-remove-entry"]
    pub fn remove_entry(self) -> (K, V);
}

impl<'a, K, V> VacantEntry<'a, K, V> {
    #[lisp = "map-entry-key"]
    pub fn key(&self) -> &K;
    #[lisp = "map-entry-key"]
    pub fn into_key(self) -> K;
    pub fn insert(self, value: V) -> &'a mut V;
    pub fn insert_entry(self, value: V) -> OccupiedEntry<'a, K, V>;
}

impl<'a, K, V: Default> Entry<'a, K, V> {
    pub fn or_default(self) -> &'a mut V;
}

impl<K: Debug, V: Debug, S> Debug for HashMap<K, V, S> {}
impl<K: Clone, V: Clone, S: Clone> Clone for HashMap<K, V, S> {}
impl<K, V, S: Default> Default for HashMap<K, V, S> {}
impl<K: Eq + Hash, V: PartialEq, S: BuildHasher> PartialEq for HashMap<K, V, S> {}
impl<K: Eq + Hash, V: Eq, S: BuildHasher> Eq for HashMap<K, V, S> {}
impl<K: Eq + Hash, V, const N: usize> From<[(K, V); N]> for HashMap<K, V> {}
impl<K: Eq + Hash, V, S: BuildHasher> Extend<(K, V)> for HashMap<K, V, S> {}
impl<K: Eq + Hash + Copy, V: Copy, S: BuildHasher> Extend<(&K, &V)> for HashMap<K, V, S> {}
impl<K: Eq + Hash, V, S: BuildHasher + Default> FromIterator<(K, V)> for HashMap<K, V, S> {}
// (by a reference to what its keys lend, to be read: there is no IndexMut)
impl<K: Eq + Hash + Borrow<Q>, Q: Eq + Hash + ?Sized, V, S: BuildHasher> Index<&Q> for HashMap<K, V, S> { type Output = V; }

impl<K: Debug, V: Debug> Debug for Entry<'_, K, V> {}
impl<K: Debug, V: Debug> Debug for OccupiedEntry<K, V> {}
impl<K: Debug, V> Debug for VacantEntry<K, V> {}

iterators! {
    Iter<'a, K, V> of (&'a K, &'a V);
    IterMut<'a, K, V> of (&'a K, &'a mut V);
    IntoIter<K, V> of (K, V);
    Keys<'a, K, V> of &'a K;
    Values<'a, K, V> of &'a V;
    ValuesMut<'a, K, V> of &'a mut V;
    IntoKeys<K, V> of K;
    IntoValues<K, V> of V;
    Drain<'a, K, V> of (K, V);
    ExtractIf<'a, K, V, F> of (K, V);
}
