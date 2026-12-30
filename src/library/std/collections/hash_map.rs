// std::collections::hash_map

use crate::borrow::Borrow;
use crate::fmt::Debug;
use crate::hash::Hash;
use crate::ops::Index;

// (the hasher that there is was in this module first, and still is)
pub use crate::hash::DefaultHasher;

#[lisp = "hash-map"]
pub struct HashMap<K, V>;

// What asks nothing of the keys,
impl<K, V> HashMap<K, V> {
    pub fn new() -> HashMap<K, V>;
    pub fn with_capacity(most: usize) -> HashMap<K, V>;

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
impl<K: Eq + Hash, V> HashMap<K, V> {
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
    pub fn shrink_to_fit(&mut self);
}

// What `entry` gives: a place in a map for a key. (Its two variants are not
// known here: docs/known-gaps.md.)
#[lisp = "map-entry"]
pub enum Entry<'a, K, V> {}

impl<'a, K, V> Entry<'a, K, V> {
    pub fn or_insert(self, value: V) -> &'a mut V;
    pub fn or_insert_with<F: FnOnce() -> V>(self, make: F) -> &'a mut V;
    pub fn or_insert_with_key<F: FnOnce(&K) -> V>(self, make: F) -> &'a mut V;
    pub fn and_modify<F: FnOnce(&mut V)>(self, change: F) -> Entry<'a, K, V>;
    #[lisp = "entry-key"]
    pub fn key(&self) -> &K;
}

impl<'a, K, V: Default> Entry<'a, K, V> {
    pub fn or_default(self) -> &'a mut V;
}

impl<K: Debug, V: Debug> Debug for HashMap<K, V> {}
impl<K: Clone, V: Clone> Clone for HashMap<K, V> {}
impl<K, V> Default for HashMap<K, V> {}
impl<K: Eq + Hash, V: PartialEq> PartialEq for HashMap<K, V> {}
impl<K: Eq + Hash, V: Eq> Eq for HashMap<K, V> {}
impl<K: Eq + Hash, V, const N: usize> From<[(K, V); N]> for HashMap<K, V> {}
impl<K: Eq + Hash, V> Extend<(K, V)> for HashMap<K, V> {}
impl<K: Eq + Hash + Copy, V: Copy> Extend<(&K, &V)> for HashMap<K, V> {}
impl<K: Eq + Hash, V> FromIterator<(K, V)> for HashMap<K, V> {}
// (by a reference to what its keys lend, to be read: there is no IndexMut)
impl<K: Eq + Hash + Borrow<Q>, Q: Eq + Hash + ?Sized, V> Index<&Q> for HashMap<K, V> { type Output = V; }

impl<K: Debug, V: Debug> Debug for Entry<K, V> {}

unsupported! {
    type Drain, ExtractIf, IntoIter, IntoKeys, IntoValues, Iter, IterMut, Keys, OccupiedEntry,
         RandomState, VacantEntry, Values, ValuesMut;
}
