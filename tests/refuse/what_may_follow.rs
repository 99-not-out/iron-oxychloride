// What may come after each kind of thing in a macro's pattern, and what may
// not: a rule is refused if the next thing could be taken for more of the
// last one. One pattern to a line; the ones that say nothing are allowed.

macro_rules! f01 { ($($e:expr)*) => {}; }
macro_rules! f02 { ($($e:expr),* $t:ty) => {}; }
macro_rules! f03 { ($e:expr $(, $r:expr)*) => {}; }
macro_rules! f04 { ($e:expr $($r:expr),*) => {}; }
macro_rules! f05 { ($a:ty $b:block) => {}; }
macro_rules! f06 { ($a:ty $b:ident) => {}; }
macro_rules! f07 { ($a:pat | $b:pat) => {}; }
macro_rules! f08 { ($a:pat_param | $b:pat_param) => {}; }
macro_rules! f09 { ($a:pat if $c:expr => $e:expr) => {}; }
macro_rules! f10 { ($a:path : $t:ty) => {}; }
macro_rules! f11 { ($a:path ; $t:ty > $u:ty >> $w:ty as $x:ty where $y:ty | $z:ty) => {}; }
macro_rules! f12 { ($a:path ( $t:ty )) => {}; }
macro_rules! f13 { ($v:vis $n:ident) => {}; }
macro_rules! f14 { ($v:vis fn) => {}; }
macro_rules! f15 { ($v:vis priv) => {}; }
macro_rules! f16 { ($v:vis + $e:expr) => {}; }
macro_rules! f17 { ($v:vis $t:ty) => {}; }
macro_rules! f18 { ($v:vis $e:expr) => {}; }
macro_rules! f19 { ($s:stmt ; $t:stmt) => {}; }
macro_rules! f20 { ($s:stmt $t:stmt) => {}; }
macro_rules! f21 { ($e:expr) => {}; ($e:expr ; $f:expr , $g:expr => $h:expr) => {}; }
macro_rules! f22 { ([$e:expr] {$f:expr} ($g:expr)) => {}; }
macro_rules! f23 { ($($e:expr),+ ; $($t:ty),+) => {}; }
macro_rules! f24 { ($($e:expr) + *) => {}; }
macro_rules! f25 { ($($e:expr)? $t:ident) => {}; }
macro_rules! f26 { ($e:expr $(+ $r:expr)*) => {}; }
macro_rules! f27 { ($($k:ident : $v:expr)*) => {}; }
macro_rules! f28 { ($($k:ident = $v:ty)* ; ) => {}; }
macro_rules! f29 { ($($a:tt)* $e:expr) => {}; }
macro_rules! f30 { ($($($e:expr),*);*) => {}; }
macro_rules! f31 { ($($($e:expr)*);*) => {}; }
macro_rules! f32 { ($t:ty [ $n:expr ]) => {}; }
macro_rules! f33 { ($t:ty { $n:expr }) => {}; }
macro_rules! f34 { ($t:ty = $n:expr , $u:ty) => {}; }
macro_rules! f35 { ($e:expr $(,)?) => {}; }
macro_rules! f36 { ($e:expr $(;)* $f:expr) => {}; }
macro_rules! f37 { ($l:lifetime $e:expr $i:ident $j:literal $m:meta $b:block $it:item $x:tt $y:tt) => {}; }
macro_rules! f38 { ($p:pat = $e:expr , $q:pat in $f:expr) => {}; }
macro_rules! f39 { ($p:pat : $t:ty) => {}; }
macro_rules! f40 { ($($v:vis)*) => {}; }
macro_rules! f41 { ($($($e:expr),*)*) => {}; }
macro_rules! f42 { ($($e:expr)?) => {}; }
macro_rules! f43 { ($($v:vis $(,)?)+) => {}; }
macro_rules! f44 { ($e:expr_2021 $f:expr_2021) => {}; }
macro_rules! f45 { ($t:ty $(, $u:ty)* $(+)?) => {}; }

fn main() {}
