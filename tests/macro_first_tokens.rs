// A rule that wants a fragment is tried only if the fragment may begin with
// the token that is there: if not, the next rule has its turn. Each macro
// here has a rule for one kind of fragment and a rule that takes anything.

macro_rules! an_expr {
    ($x:expr) => { println!("expr       {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not expr   {}", stringify!($($rest)*)) };
}

macro_rules! a_type {
    ($x:ty) => { println!("type       {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not type   {}", stringify!($($rest)*)) };
}

macro_rules! a_pattern {
    ($x:pat) => { println!("pat        {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not pat    {}", stringify!($($rest)*)) };
}

macro_rules! a_plain_pattern {
    ($x:pat_param) => { println!("param      {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not param  {}", stringify!($($rest)*)) };
}

macro_rules! a_path {
    ($x:path) => { println!("path       {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not path   {}", stringify!($($rest)*)) };
}

macro_rules! a_block {
    ($x:block) => { println!("block      {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not block  {}", stringify!($($rest)*)) };
}

macro_rules! a_visibility {
    ($x:vis) => { println!("vis        [{}]", stringify!($x)) };
    ($($rest:tt)*) => { println!("not vis    {}", stringify!($($rest)*)) };
}

macro_rules! a_statement {
    ($x:stmt) => { println!("stmt       {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not stmt   {}", stringify!($($rest)*)) };
}

macro_rules! an_item {
    ($x:item) => { println!("item       {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not item   {}", stringify!($($rest)*)) };
}

macro_rules! an_attribute {
    ($x:meta) => { println!("meta       {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not meta   {}", stringify!($($rest)*)) };
}

macro_rules! a_literal {
    ($x:literal) => { println!("literal    {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not lit    {}", stringify!($($rest)*)) };
}

macro_rules! a_lifetime {
    ($x:lifetime) => { println!("lifetime   {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not life   {}", stringify!($($rest)*)) };
}

macro_rules! a_name {
    ($x:ident) => { println!("ident      {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not ident  {}", stringify!($($rest)*)) };
}

macro_rules! one_token {
    ($x:tt) => { println!("tt         {}", stringify!($x)) };
    ($($rest:tt)*) => { println!("not one    {}", stringify!($($rest)*)) };
}

fn main() {
    an_expr!(tide);
    an_expr!(r#fn);
    an_expr!(-4);
    an_expr!(!ebb);
    an_expr!(*ebb);
    an_expr!(&&ebb);
    an_expr!(..);
    an_expr!(..=ebb);
    an_expr!(ebb..);
    an_expr!(|| ebb);
    an_expr!(|flow| flow + 1);
    an_expr!('spring: loop {});
    an_expr!(if ebb { 1 } else { 2 });
    an_expr!(neap = 3);
    an_expr!(return);
    an_expr!(break 'spring);
    an_expr!(<u8>::MAX);
    an_expr!(::std::mem::drop);
    an_expr!(#[allow(unused)] ebb);
    an_expr!(tide { height: 2 });
    an_expr!([ebb, flow]);
    an_expr!((ebb));
    an_expr!({ ebb });
    an_expr!();
    an_expr!(_);
    an_expr!(let);
    an_expr!(const);
    an_expr!(struct Tide;);
    an_expr!(<-);
    an_expr!(,);
    an_expr!(;);
    an_expr!(= 3);
    an_expr!(+ 3);
    an_expr!(? ebb);
    an_expr!(@ ebb);
    an_expr!(=> ebb);
    an_expr!(-> ebb);
    an_expr!(> ebb);
    an_expr!(. ebb);
    an_expr!(: ebb);
    an_expr!(/ 2);
    an_expr!(% 2);
    an_expr!(^ 2);
    an_expr!(ebb flow);
    an_expr!(ebb, flow);

    a_type!(Tide);
    a_type!(_);
    a_type!(!);
    a_type!(&Tide);
    a_type!(&&Tide);
    a_type!(&'static str);
    a_type!([u8; 4]);
    a_type!((u8, u8));
    a_type!(fn(u8) -> u8);
    a_type!(dyn Fn() + Send);
    a_type!(impl Copy);
    a_type!(Vec<Vec<u8>>);
    a_type!(<Tide as Rise>::Height);
    a_type!(::std::string::String);
    a_type!(gauge(u8));
    a_type!(4);
    a_type!(-4);
    a_type!("spring");
    a_type!(if);
    a_type!(<-);
    a_type!(+ Tide);
    a_type!({ Tide });
    a_type!(#[allow(unused)] Tide);
    a_type!(Tide, Tide);

    a_pattern!(ebb);
    a_pattern!(_);
    a_pattern!(4);
    a_pattern!(-4);
    a_pattern!("spring");
    a_pattern!('s');
    a_pattern!(true);
    a_pattern!(1..=4);
    a_pattern!(4..);
    a_pattern!(..);
    a_pattern!(..ebb);
    a_pattern!(Some(ebb));
    a_pattern!(Tide { height, .. });
    a_pattern!(tide { height });
    a_pattern!((ebb, _));
    a_pattern!([ebb, .., flow]);
    a_pattern!(&ebb);
    a_pattern!(&&ebb);
    a_pattern!(&mut ebb);
    a_pattern!(ref ebb);
    a_pattern!(ref mut ebb);
    a_pattern!(mut ebb);
    a_pattern!(ebb @ 1..=4);
    a_pattern!(ebb | flow);
    a_pattern!(| ebb);
    a_pattern!(Tide::High);
    a_pattern!(::tides::Tide::High);
    a_pattern!(!);
    a_pattern!(!ebb);
    a_pattern!(..=);
    a_pattern!(..=ebb);
    a_pattern!(<-);
    a_pattern!('spring);
    a_pattern!(*ebb);
    a_pattern!(# ebb);
    a_pattern!(? ebb);
    a_pattern!({ ebb });
    a_pattern!(= ebb);
    a_pattern!(ebb, flow);

    a_plain_pattern!(ebb);
    a_plain_pattern!(Some(ebb | flow));
    a_plain_pattern!(ebb | flow);
    a_plain_pattern!(| ebb);
    a_plain_pattern!(..=ebb);
    a_plain_pattern!(!);

    a_path!(tide);
    a_path!(tides::Tide);
    a_path!(::tides::Tide);
    a_path!(crate::tides);
    a_path!(self::tides);
    a_path!(super::tides);
    a_path!(Self::High);
    a_path!(Vec<u8>);
    a_path!(Vec::<u8>);
    a_path!(Vec::<u8>::new);
    a_path!(Fn(u8) -> u8);
    a_path!(r#fn::r#if);
    a_path!(4);
    a_path!(<Tide>::High);
    a_path!(&tide);
    a_path!((tide));
    a_path!('spring);
    a_path!(-tide);
    a_path!(tide.height);
    a_path!(tide, tide);

    a_block!({});
    a_block!({ ebb });
    a_block!({ let ebb = 1; ebb });
    a_block!(ebb);
    a_block!(unsafe { ebb });
    a_block!('spring: { ebb });
    a_block!((ebb));
    a_block!({ ebb } flow);

    a_visibility!(pub);
    a_visibility!(pub(crate));
    a_visibility!(pub(super));
    a_visibility!(pub(self));
    a_visibility!(pub(in crate::tides));
    a_visibility!();
    a_visibility!(ebb);
    a_visibility!(pub ebb);
    a_visibility!(pub (ebb));
    a_visibility!(crate);
    a_visibility!(,);
    a_visibility!(4);

    a_statement!(let ebb = 1);
    a_statement!(let (ebb, flow): (u8, u8));
    a_statement!(ebb += 1);
    a_statement!(ebb());
    a_statement!(;);
    a_statement!(struct Tide;);
    a_statement!(fn rise() {});
    a_statement!(#[inline] fn fall() {});
    a_statement!(return 4);
    a_statement!(if ebb {});
    a_statement!(tide { height: 2 });
    a_statement!(let ebb = 1;);
    a_statement!(ebb;);
    a_statement!(ebb; flow);

    an_item!(fn rise() {});
    an_item!(pub fn fall() {});
    an_item!(struct Tide;);
    an_item!(pub(crate) struct Gauge { height: u8 });
    an_item!(enum Turn { Ebb, Flow });
    an_item!(const HIGH: u8 = 4;);
    an_item!(static LOW: u8 = 1;);
    an_item!(type Height = u8;);
    an_item!(mod tides {});
    an_item!(use tides::Tide;);
    an_item!(trait Rise {});
    an_item!(impl Tide {});
    an_item!(#[derive(Debug)] struct Slack;);
    an_item!(macro_rules! turn { () => {} });
    an_item!(turn! {});
    an_item!();

    an_attribute!(inline);
    an_attribute!(derive(Debug, Clone));
    an_attribute!(doc = "high water");
    an_attribute!(cfg(not(test)));
    an_attribute!(tides::gauge(metres));
    an_attribute!(::tides::gauge);
    an_attribute!(4);
    an_attribute!("high water");
    an_attribute!(#[inline]);
    an_attribute!(&inline);
    an_attribute!(inline, cold);

    a_literal!(4);
    a_literal!(-4);
    a_literal!(- 4);
    a_literal!(4.5);
    a_literal!(-4.5e3);
    a_literal!("spring");
    a_literal!('s');
    a_literal!(b's');
    a_literal!(b"spring");
    a_literal!(r"spring");
    a_literal!(0xff_u8);
    a_literal!(true);
    a_literal!(false);
    a_literal!(ebb);
    a_literal!(+4);
    a_literal!(!true);
    a_literal!((4));
    a_literal!(4 + 4);

    a_lifetime!('spring);
    a_lifetime!('static);
    a_lifetime!('_);
    a_lifetime!(spring);
    a_lifetime!('s');
    a_lifetime!('spring 'neap);

    a_name!(ebb);
    a_name!(fn);
    a_name!(true);
    a_name!(self);
    a_name!(Self);
    a_name!(crate);
    a_name!(r#fn);
    a_name!(_ebb);
    a_name!(_);
    a_name!(4);
    a_name!('spring);
    a_name!(ebb flow);

    one_token!(ebb);
    one_token!(4);
    one_token!("spring");
    one_token!('spring);
    one_token!(<-);
    one_token!(->);
    one_token!(=>);
    one_token!(::);
    one_token!(..=);
    one_token!(...);
    one_token!(>>=);
    one_token!(&&);
    one_token!(||);
    one_token!(#);
    one_token!($);
    one_token!(());
    one_token!([ebb flow]);
    one_token!({ ebb; flow });
    one_token!(-4);
    one_token!(ebb flow);
    one_token!(> >);
    one_token!(>>);
    one_token!();
}
