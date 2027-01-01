/// A hold on one pair of a map, to read it: `Ref`, and `RefMulti` of an
/// iterator's.
macro_rules! reads {
    ($name:ident) => {
        pub struct $name<'a, K, V> {
            held: Arc<Held<K, V>>,
            map: PhantomData<&'a V>,
        }

        impl<'a, K, V> $name<'a, K, V> {
            pub(crate) fn to(held: Arc<Held<K, V>>) -> Self {
                held.read();
                $name { held, map: PhantomData }
            }

            pub fn key(&self) -> &K {
                &self.held.key
            }

            pub fn value(&self) -> &V {
                // SAFETY: `to` has called `read`, and `drop` calls `leave`
                unsafe { self.held.get() }
            }

            pub fn pair(&self) -> (&K, &V) {
                (self.key(), self.value())
            }
        }

        impl<'a, K, V> Deref for $name<'a, K, V> {
            type Target = V;

            fn deref(&self) -> &V {
                self.value()
            }
        }

        impl<'a, K, V> Drop for $name<'a, K, V> {
            fn drop(&mut self) {
                self.held.leave();
            }
        }

        impl<'a, K: fmt::Debug, V: fmt::Debug> fmt::Debug for $name<'a, K, V> {
            fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.debug_struct(stringify!($name)).field("k", self.key()).field("v", self.value()).finish()
            }
        }
    };
}

pub mod one {
    use crate::held::Held;
    use std::fmt;
    use std::marker::PhantomData;
    use std::ops::{Deref, DerefMut};
    use std::sync::Arc;

    reads!(Ref);

    /// A hold on one pair of a map, to change it.
    pub struct RefMut<'a, K, V> {
        held: Arc<Held<K, V>>,
        map: PhantomData<&'a mut V>,
    }

    impl<'a, K, V> RefMut<'a, K, V> {
        pub(crate) fn to(held: Arc<Held<K, V>>) -> Self {
            held.write();
            RefMut { held, map: PhantomData }
        }

        pub fn key(&self) -> &K {
            &self.held.key
        }

        pub fn value(&self) -> &V {
            // SAFETY: `to` has called `write`, and `drop` calls `leave`
            unsafe { self.held.get() }
        }

        pub fn value_mut(&mut self) -> &mut V {
            // SAFETY: as in `value`
            unsafe { self.held.get_mut() }
        }
    }

    impl<'a, K, V> Deref for RefMut<'a, K, V> {
        type Target = V;

        fn deref(&self) -> &V {
            self.value()
        }
    }

    impl<'a, K, V> DerefMut for RefMut<'a, K, V> {
        fn deref_mut(&mut self) -> &mut V {
            self.value_mut()
        }
    }

    impl<'a, K, V> Drop for RefMut<'a, K, V> {
        fn drop(&mut self) {
            self.held.leave();
        }
    }
}

pub mod multiple {
    use crate::held::Held;
    use std::fmt;
    use std::marker::PhantomData;
    use std::ops::Deref;
    use std::sync::Arc;

    reads!(RefMulti);
}

pub mod entry {
    use super::one::RefMut;
    use crate::held::Held;
    use crate::Pairs;
    use std::hash::{BuildHasher, Hash};
    use std::sync::{Arc, RwLockWriteGuard};

    /// The place of a key in a map, which is locked until it is filled.
    pub struct Entry<'a, K, V, S> {
        pairs: RwLockWriteGuard<'a, Pairs<K, V, S>>,
        key: K,
    }

    impl<'a, K: Eq + Hash + Clone, V, S: BuildHasher> Entry<'a, K, V, S> {
        pub(crate) fn new(pairs: RwLockWriteGuard<'a, Pairs<K, V, S>>, key: K) -> Self {
            Entry { pairs, key }
        }

        pub fn key(&self) -> &K {
            &self.key
        }

        pub fn or_insert_with(mut self, make: impl FnOnce() -> V) -> RefMut<'a, K, V> {
            let held = match self.pairs.get(&self.key) {
                Some(held) => held.clone(),
                None => {
                    let held = Arc::new(Held::new(self.key.clone(), make()));
                    self.pairs.insert(self.key, held.clone());
                    held
                }
            };
            // (somebody may be reading it, who wants the map before they let go)
            drop(self.pairs);
            RefMut::to(held)
        }

        pub fn or_insert(self, value: V) -> RefMut<'a, K, V> {
            self.or_insert_with(|| value)
        }

        pub fn or_default(self) -> RefMut<'a, K, V>
        where
            V: Default,
        {
            self.or_insert_with(V::default)
        }
    }
}
