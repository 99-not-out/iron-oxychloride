//! An enum of many variants, most of which hold the enum itself: what a syntax
//! tree is. It takes no longer to compile than another.

#[derive(Debug, Clone, PartialEq)]
enum Expr {
    Neg(Box<Expr>),
    Not(Box<Expr>),
    Paren(Box<Expr>),
    Add(Box<Expr>, Box<Expr>),
    Sub(Box<Expr>, Box<Expr>),
    Mul(Box<Expr>, Box<Expr>),
    Div(Box<Expr>, Box<Expr>),
    Less(Box<Expr>, Box<Expr>),
    Same(Box<Expr>, Box<Expr>),
    And(Box<Expr>, Box<Expr>),
    Or(Box<Expr>, Box<Expr>),
    If {
        test: Box<Expr>,
        then: Box<Expr>,
        other: Option<Box<Expr>>,
    },
    Let {
        name: String,
        value: Box<Expr>,
        body: Box<Expr>,
    },
    Call(String, Vec<Expr>),
    Row(Vec<Expr>),
    At(Box<Expr>, Box<Expr>),
    Return(Option<Box<Expr>>),
    Int(i64),
    Bool(bool),
    Text(String),
    Name(String),
    Unit,
    Hole,
}

use Expr::*;

fn b(e: Expr) -> Box<Expr> {
    Box::new(e)
}

impl Expr {
    fn depth(&self) -> usize {
        1 + match self {
            Neg(a) | Not(a) | Paren(a) => a.depth(),
            Add(x, y) | Sub(x, y) | Mul(x, y) | Div(x, y) | Less(x, y) => x.depth().max(y.depth()),
            Same(x, y) | And(x, y) | Or(x, y) | At(x, y) => x.depth().max(y.depth()),
            If { test, then, other } => {
                let other = other.as_ref().map_or(0, |e| e.depth());
                test.depth().max(then.depth()).max(other)
            }
            Let { value, body, .. } => value.depth().max(body.depth()),
            Call(_, all) | Row(all) => all.iter().map(Expr::depth).max().unwrap_or(0),
            Return(Some(e)) => e.depth(),
            Return(None) | Int(_) | Bool(_) | Text(_) | Name(_) | Unit | Hole => 0,
        }
    }

    fn value(&self, names: &mut Vec<(String, i64)>) -> Option<i64> {
        Some(match self {
            Neg(a) => -a.value(names)?,
            Paren(a) => a.value(names)?,
            Add(x, y) => x.value(names)? + y.value(names)?,
            Sub(x, y) => x.value(names)? - y.value(names)?,
            Mul(x, y) => x.value(names)? * y.value(names)?,
            Div(x, y) => x.value(names)?.checked_div(y.value(names)?)?,
            Less(x, y) => (x.value(names)? < y.value(names)?) as i64,
            If {
                test,
                then,
                other: Some(other),
            } => {
                if test.value(names)? != 0 {
                    then.value(names)?
                } else {
                    other.value(names)?
                }
            }
            Let { name, value, body } => {
                let value = value.value(names)?;
                names.push((name.clone(), value));
                let out = body.value(names);
                names.pop();
                out?
            }
            Name(name) => names.iter().rev().find(|(n, _)| n == name)?.1,
            Int(n) => *n,
            _ => return None,
        })
    }

    fn without_parens(self) -> Expr {
        match self {
            Paren(inner) => inner.without_parens(),
            Neg(a) => match a.without_parens() {
                Neg(twice) => *twice,
                other => Neg(b(other)),
            },
            Add(x, y) => Add(b(x.without_parens()), b(y.without_parens())),
            Mul(x, y) => Mul(b(x.without_parens()), b(y.without_parens())),
            Row(all) => Row(all.into_iter().map(Expr::without_parens).collect()),
            other => other,
        }
    }
}

fn main() {
    let sum = Add(
        b(Int(2)),
        b(Mul(
            b(Int(3)),
            b(Paren(b(Neg(b(Paren(b(Neg(b(Int(5)))))))))),
        )),
    );
    println!("{} {:?}", sum.depth(), sum.value(&mut vec![]));
    let plain = sum.clone().without_parens();
    println!("{plain:?} {}", plain == sum);
    let scope = Let {
        name: "x".to_string(),
        value: b(sum),
        body: b(If {
            test: b(Less(b(Name("x".into())), b(Int(10)))),
            then: b(Unit),
            other: Some(b(Sub(b(Name("x".into())), b(Int(1))))),
        }),
    };
    println!("{} {:?}", scope.depth(), scope.value(&mut vec![]));
    println!("{:?}", Div(b(Int(1)), b(Int(0))).value(&mut vec![]));
    let rest = [
        Not(b(Bool(true))),
        Same(b(Text("a".into())), b(Hole)),
        And(b(Unit), b(Or(b(Hole), b(Unit)))),
        Call("f".into(), vec![Return(None), Return(Some(b(Int(1))))]),
        At(b(Row(vec![])), b(Int(0))),
        If {
            test: b(Hole),
            then: b(Hole),
            other: None,
        },
    ];
    for e in &rest {
        println!("{} {:?} {e:?}", e.depth(), e.value(&mut vec![]));
    }
}
