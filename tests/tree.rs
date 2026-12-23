// Recursive data: a binary search tree and a linked list, with Box and Option.
#[derive(Debug)]
enum Tree {
    Leaf,
    Node(Box<Tree>, i32, Box<Tree>),
}

impl Tree {
    fn new() -> Tree {
        Tree::Leaf
    }

    fn insert(self, value: i32) -> Tree {
        match self {
            Tree::Leaf => Tree::Node(Box::new(Tree::Leaf), value, Box::new(Tree::Leaf)),
            Tree::Node(left, v, right) => {
                if value < v {
                    Tree::Node(Box::new(left.insert(value)), v, right)
                } else {
                    Tree::Node(left, v, Box::new(right.insert(value)))
                }
            }
        }
    }

    fn depth(&self) -> usize {
        match self {
            Tree::Leaf => 0,
            Tree::Node(left, _, right) => 1 + left.depth().max(right.depth()),
        }
    }

    fn sum(&self) -> i32 {
        match self {
            Tree::Leaf => 0,
            Tree::Node(left, v, right) => left.sum() + v + right.sum(),
        }
    }

    fn contains(&self, value: i32) -> bool {
        match self {
            Tree::Leaf => false,
            Tree::Node(left, v, right) => {
                if value == *v {
                    true
                } else if value < *v {
                    left.contains(value)
                } else {
                    right.contains(value)
                }
            }
        }
    }

    fn in_order(&self, out: &mut Vec<i32>) {
        if let Tree::Node(left, v, right) = self {
            left.in_order(out);
            out.push(*v);
            right.in_order(out);
        }
    }
}

struct Node {
    value: i32,
    next: Option<Box<Node>>,
}

struct List {
    head: Option<Box<Node>>,
    len: usize,
}

impl List {
    fn new() -> List {
        List { head: None, len: 0 }
    }

    fn push(&mut self, value: i32) {
        let old = self.head.take();
        self.head = Some(Box::new(Node { value, next: old }));
        self.len += 1;
    }

    fn pop(&mut self) -> Option<i32> {
        match self.head.take() {
            None => None,
            Some(node) => {
                self.head = node.next;
                self.len -= 1;
                Some(node.value)
            }
        }
    }

    fn sum(&self) -> i32 {
        let mut total = 0;
        let mut cursor = &self.head;
        while let Some(node) = cursor {
            total += node.value;
            cursor = &node.next;
        }
        total
    }

    fn reverse(&mut self) {
        let mut prev: Option<Box<Node>> = None;
        let mut current = self.head.take();
        while let Some(mut node) = current {
            current = node.next.take();
            node.next = prev;
            prev = Some(node);
        }
        self.head = prev;
    }

    fn to_vec(&self) -> Vec<i32> {
        let mut out = Vec::new();
        let mut cursor = &self.head;
        while let Some(node) = cursor {
            out.push(node.value);
            cursor = &node.next;
        }
        out
    }
}

fn main() {
    let mut tree = Tree::new();
    for v in [50, 30, 70, 20, 40, 60, 80, 35, 45, 65] {
        tree = tree.insert(v);
    }
    let mut sorted = Vec::new();
    tree.in_order(&mut sorted);
    println!("in order: {:?}", sorted);
    println!("depth {} sum {} has 65: {} has 66: {}", tree.depth(), tree.sum(), tree.contains(65), tree.contains(66));
    let small = Tree::new().insert(2).insert(1).insert(3);
    println!("{:?}", small);

    let mut list = List::new();
    for i in 1..=5 {
        list.push(i * i);
    }
    println!("{:?} len {} sum {}", list.to_vec(), list.len, list.sum());
    list.reverse();
    println!("reversed {:?}", list.to_vec());
    println!("{:?} {:?}", list.pop(), list.pop());
    println!("{:?} len {}", list.to_vec(), list.len);
    while let Some(v) = list.pop() {
        print!("{} ", v);
    }
    println!("| empty: {:?} len {}", list.pop(), list.len);
}
