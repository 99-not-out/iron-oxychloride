// std::collections: each collection in its own module, and by its name here.

#[alloc] pub mod binary_heap;
#[alloc] pub mod btree_map;
#[alloc] pub mod btree_set;
pub mod hash_map;
pub mod hash_set;
#[alloc] pub mod linked_list;
#[alloc] pub mod vec_deque;

pub use self::binary_heap::BinaryHeap;
pub use self::btree_map::BTreeMap;
pub use self::btree_set::BTreeSet;
pub use self::hash_map::HashMap;
pub use self::hash_set::HashSet;
pub use self::linked_list::LinkedList;
pub use self::vec_deque::VecDeque;

unsupported! { type TryReserveError; }
#[std] #[unsupported] pub struct Bound;
