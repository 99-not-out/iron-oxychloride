//! A stand-in for the crate `dashmap`: a map that several threads may change
//! at once. The map is locked only while something is looked for in it. What
//! was found is locked by itself, for as long as somebody holds it; so a key
//! has to be one that can be cloned, which the crate's own need not.

mod held;
pub mod mapref;

use held::Held;
use mapref::entry::Entry;
use mapref::multiple::RefMulti;
use mapref::one::{Ref, RefMut};
use std::borrow::Borrow;
use std::collections::hash_map::RandomState;
use std::collections::HashMap;
use std::fmt;
use std::hash::{BuildHasher, Hash};
use std::sync::{Arc, PoisonError, RwLock, RwLockReadGuard, RwLockWriteGuard};

pub(crate) type Pairs<K, V, S> = HashMap<K, Arc<Held<K, V>>, S>;

pub struct DashMap<K, V, S = RandomState> {
    pairs: RwLock<Pairs<K, V, S>>,
}

impl<K: Eq + Hash + Clone, V> DashMap<K, V> {
    pub fn new() -> Self {
        Self::with_hasher(RandomState::new())
    }
}

impl<K: Eq + Hash + Clone, V, S: BuildHasher> DashMap<K, V, S> {
    pub fn with_hasher(hasher: S) -> Self {
        DashMap { pairs: RwLock::new(HashMap::with_hasher(hasher)) }
    }

    fn read(&self) -> RwLockReadGuard<'_, Pairs<K, V, S>> {
        self.pairs.read().unwrap_or_else(PoisonError::into_inner)
    }

    fn write(&self) -> RwLockWriteGuard<'_, Pairs<K, V, S>> {
        self.pairs.write().unwrap_or_else(PoisonError::into_inner)
    }

    fn find<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> Option<Arc<Held<K, V>>>
    where
        K: Borrow<Q>,
    {
        self.read().get(key).cloned()
    }

    pub fn len(&self) -> usize {
        self.read().len()
    }

    pub fn is_empty(&self) -> bool {
        self.read().is_empty()
    }

    pub fn clear(&self) {
        self.write().clear();
    }

    pub fn contains_key<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> bool
    where
        K: Borrow<Q>,
    {
        self.read().contains_key(key)
    }

    pub fn get<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> Option<Ref<'_, K, V>>
    where
        K: Borrow<Q>,
    {
        self.find(key).map(Ref::to)
    }

    pub fn get_mut<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> Option<RefMut<'_, K, V>>
    where
        K: Borrow<Q>,
    {
        self.find(key).map(RefMut::to)
    }

    pub fn insert(&self, key: K, value: V) -> Option<V> {
        let held = Arc::new(Held::new(key.clone(), value));
        let before = self.write().insert(key, held);
        before.and_then(|held| held::last_of(held)).map(|(_, value)| value)
    }

    pub fn remove<Q: Eq + Hash + ?Sized>(&self, key: &Q) -> Option<(K, V)>
    where
        K: Borrow<Q>,
    {
        let held = self.write().remove(key)?;
        held::last_of(held)
    }

    pub fn entry(&self, key: K) -> Entry<'_, K, V, S> {
        Entry::new(self.write(), key)
    }

    /// Those that were there when it was called.
    pub fn iter(&self) -> impl Iterator<Item = RefMulti<'_, K, V>> + '_ {
        let pairs: Vec<_> = self.read().values().cloned().collect();
        pairs.into_iter().map(RefMulti::to)
    }
}

impl<K: Eq + Hash + Clone, V, S: BuildHasher + Default> Default for DashMap<K, V, S> {
    fn default() -> Self {
        Self::with_hasher(S::default())
    }
}

impl<K: Eq + Hash + Clone + fmt::Debug, V: fmt::Debug, S: BuildHasher> fmt::Debug for DashMap<K, V, S> {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let mut map = f.debug_map();
        for pair in self.iter() {
            map.entry(pair.key(), pair.value());
        }
        map.finish()
    }
}
