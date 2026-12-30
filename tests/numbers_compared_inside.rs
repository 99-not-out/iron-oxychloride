// What a number is, where it is in a Vec, an array or a slice that is compared with another:
// what the other one holds says so, also where the body says only further on what that is.
fn main() {
    let mut v = vec![1, 2];
    let same = v == vec![1, 2];
    v.push(3u8);
    println!("{} {:?}", same, v);

    let a = [1, 2, 3];
    let b = a == [1, 2, 3];
    let c: [u16; 3] = a;
    println!("{} {:?}", b, c);

    let mut f = vec![1.5, 2.5];
    let g = f == vec![1.5, 2.5];
    f.push(3.5f32);
    println!("{} {:?}", g, f);

    let mut n = vec![vec![1], vec![2, 3]];
    let m = n == vec![vec![1], vec![2, 3]];
    n.push(vec![4i64]);
    println!("{} {:?}", m, n);

    let mut w = Vec::new();
    w.push(7);
    assert_eq!(w, vec![7]);
    assert_ne!(w, [8]);
    let total: u64 = w.iter().sum();
    println!("{}", total);

    let x: Vec<u8> = vec![1];
    println!("{} {} {}", x == vec![1], x == [1], &x[..] == &[1][..]);
    println!("{} {}", vec![1, 2] == [1u8, 2], [1, 2] == vec![1u8, 2][..]);

    let empty: Vec<u16> = Vec::new();
    println!("{} {}", empty == vec![], empty == Vec::new());
    let maybe = vec![Some(1u8), None];
    println!("{} {}", maybe == vec![Some(1), None], maybe == [None, None]);
    let words = vec![String::from("a"), String::from("b")];
    println!("{} {}", words == vec!["a", "b"], words == ["a", "c"]);
}
