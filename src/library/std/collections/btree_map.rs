// std::collections::btree_map

use crate::borrow::Borrow;
use crate::fmt::Debug;
use crate::hash::Hash;
use crate::ops::{Index, RangeBounds};

#[lisp = "btree-map"]
pub struct BTreeMap<K, V>;

// What finds its way by the order of the keys asks for one.
impl<K, V> BTreeMap<K, V> {
    pub fn new() -> BTreeMap<K, V>;

    #[lisp = "sorted-count"]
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
    pub fn clear(&mut self);

    pub fn insert(&mut self, key: K, value: V) -> Option<V>
    where
        K: Ord;
    #[lisp = "make-map-entry"]
    pub fn entry(&mut self, key: K) -> Entry<'_, K, V>
    where
        K: Ord;

    // (by a reference to whatever a key lends itself as)
    #[lisp = "hash-map-get"]
    pub fn get<Q: Ord + ?Sized>(&self, key: &Q) -> Option<&V>
    where
        K: Borrow<Q> + Ord;
    pub fn get_mut<Q: Ord + ?Sized>(&mut self, key: &Q) -> Option<&mut V>
    where
        K: Borrow<Q> + Ord;
    #[lisp = "hash-map-get-key-value"]
    pub fn get_key_value<Q: Ord + ?Sized>(&self, key: &Q) -> Option<(&K, &V)>
    where
        K: Borrow<Q> + Ord;
    #[lisp = "hash-map-contains-key"]
    pub fn contains_key<Q: Ord + ?Sized>(&self, key: &Q) -> bool
    where
        K: Borrow<Q> + Ord;
    pub fn remove<Q: Ord + ?Sized>(&mut self, key: &Q) -> Option<V>
    where
        K: Borrow<Q> + Ord;
    #[lisp = "hash-map-remove-entry"]
    pub fn remove_entry<Q: Ord + ?Sized>(&mut self, key: &Q) -> Option<(K, V)>
    where
        K: Borrow<Q> + Ord;

    // from either end, and between two keys
    pub fn first_entry(&mut self) -> Option<OccupiedEntry<'_, K, V>>
    where
        K: Ord;
    pub fn last_entry(&mut self) -> Option<OccupiedEntry<'_, K, V>>
    where
        K: Ord;
    pub fn first_key_value(&self) -> Option<(&K, &V)>
    where
        K: Ord;
    pub fn last_key_value(&self) -> Option<(&K, &V)>
    where
        K: Ord;
    pub fn pop_first(&mut self) -> Option<(K, V)>
    where
        K: Ord;
    pub fn pop_last(&mut self) -> Option<(K, V)>
    where
        K: Ord;
    #[lisp = "sorted-range"]
    pub fn range<Q: Ord + ?Sized, R: RangeBounds<Q>>(&self, range: R)
        -> impl Iterator<Item = (&K, &V)>
    where
        K: Borrow<Q> + Ord;
    pub fn range_mut<Q: Ord + ?Sized, R: RangeBounds<Q>>(&mut self, range: R)
        -> impl Iterator<Item = (&K, &mut V)>
    where
        K: Borrow<Q> + Ord;

    // many at once
    #[lisp = "sorted-split-off"]
    pub fn split_off<Q: Ord + ?Sized>(&mut self, key: &Q) -> BTreeMap<K, V>
    where
        K: Borrow<Q> + Ord;
    pub fn append(&mut self, other: &mut BTreeMap<K, V>)
    where
        K: Ord;
    pub fn retain<F: FnMut(&K, &mut V) -> bool>(&mut self, keep: F)
    where
        K: Ord;
    pub fn extract_if<F: FnMut(&K, &mut V) -> bool, R: RangeBounds<K>>(&mut self, range: R, passes: F)
        -> ExtractIf<'_, K, V, R, F>
    where
        K: Ord;
}

// What `entry` gives: a place in a map for a key, as hash_map.rs has it. A program may ask
// whether something is there by matching it, and has the place in hand then.
// At run time all three are the one thing, a MAP-ENTRY (rt-hash.lisp).
#[records = "entry"]
pub enum Entry<'a, K: 'a, V: 'a> {
    Vacant(VacantEntry<'a, K, V>),
    Occupied(OccupiedEntry<'a, K, V>),
}
#[lisp = "ordered-occupied-entry"]
pub struct OccupiedEntry<'a, K, V>;
#[lisp = "ordered-vacant-entry"]
pub struct VacantEntry<'a, K, V>;

impl<'a, K: Ord, V> Entry<'a, K, V> {
    pub fn or_insert(self, value: V) -> &'a mut V;
    pub fn or_insert_with<F: FnOnce() -> V>(self, make: F) -> &'a mut V;
    pub fn or_insert_with_key<F: FnOnce(&K) -> V>(self, make: F) -> &'a mut V;
    pub fn and_modify<F: FnOnce(&mut V)>(self, change: F) -> Entry<'a, K, V>;
    #[lisp = "entry-key"]
    pub fn key(&self) -> &K;
    pub fn insert_entry(self, value: V) -> OccupiedEntry<'a, K, V>;
}

impl<'a, K: Ord, V> OccupiedEntry<'a, K, V> {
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

impl<'a, K: Ord, V> VacantEntry<'a, K, V> {
    #[lisp = "map-entry-key"]
    pub fn key(&self) -> &K;
    #[lisp = "map-entry-key"]
    pub fn into_key(self) -> K;
    pub fn insert(self, value: V) -> &'a mut V;
    pub fn insert_entry(self, value: V) -> OccupiedEntry<'a, K, V>;
}

impl<'a, K: Ord, V: Default> Entry<'a, K, V> {
    pub fn or_default(self) -> &'a mut V;
}

impl<K: Debug + Ord, V: Debug> Debug for Entry<'_, K, V> {}
impl<K: Debug + Ord, V: Debug> Debug for OccupiedEntry<K, V> {}
impl<K: Debug + Ord, V> Debug for VacantEntry<K, V> {}

of_both!(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash of BTreeMap);
impl<K, V> Default for BTreeMap<K, V> {}
impl<K: Ord, V, const N: usize> From<[(K, V); N]> for BTreeMap<K, V> {}
impl<K: Ord, V> Extend<(K, V)> for BTreeMap<K, V> {}
impl<K: Ord + Copy, V: Copy> Extend<(&K, &V)> for BTreeMap<K, V> {}
impl<K: Ord, V> FromIterator<(K, V)> for BTreeMap<K, V> {}
// (by a reference to what its keys lend, to be read: there is no IndexMut)
impl<K: Borrow<Q> + Ord, Q: Ord + ?Sized, V> Index<&Q> for BTreeMap<K, V> { type Output = V; }

iterators! {
    Iter<'a, K, V> of (&'a K, &'a V);
    IterMut<'a, K, V> of (&'a K, &'a mut V);
    IntoIter<K, V> of (K, V);
    Keys<'a, K, V> of &'a K;
    Values<'a, K, V> of &'a V;
    ValuesMut<'a, K, V> of &'a mut V;
    IntoKeys<K, V> of K;
    IntoValues<K, V> of V;
    Range<'a, K, V> of (&'a K, &'a V);
    RangeMut<'a, K, V> of (&'a K, &'a mut V);
    ExtractIf<'a, K, V, R, F> of (K, V);
}
