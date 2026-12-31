// std::net: addresses, and connections over TCP.

use crate::cmp::{Eq, Ord, PartialEq, PartialOrd};
use crate::convert::{From, Into};
use crate::error::Error;
use crate::fmt::{Debug, Display};
use crate::hash::Hash;
use crate::io::{self, Read, Write};
use crate::str::FromStr;
use crate::time::Duration;

#[lisp = "ipv4-addr"]
pub struct Ipv4Addr;
#[lisp = "ipv6-addr"]
pub struct Ipv6Addr;
#[lisp = "ip-addr"]
pub enum IpAddr {
    V4(Ipv4Addr),
    V6(Ipv6Addr),
}
#[lisp = "socket-addr-v4"]
pub struct SocketAddrV4;
#[lisp = "socket-addr-v6"]
pub struct SocketAddrV6;
#[lisp = "socket-addr"]
pub enum SocketAddr {
    V4(SocketAddrV4),
    V6(SocketAddrV6),
}
#[lisp = "addr-parse-error"]
pub struct AddrParseError;
#[std]
#[lisp = "tcp-stream"]
pub struct TcpStream;
#[std]
#[lisp = "tcp-listener"]
pub struct TcpListener;

implement!(Debug, Display, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash
    for Ipv4Addr, Ipv6Addr, IpAddr, SocketAddrV4, SocketAddrV6, SocketAddr);
implement!(Debug, Display, Clone, PartialEq, Eq, Error for AddrParseError);
implement!(Debug for TcpStream, TcpListener);
implement!(Read for TcpStream, &TcpStream);
implement!(Write for TcpStream, &TcpStream);

// ------------------------------------------------------------------
// An address of IPv4

impl Ipv4Addr {
    pub const BITS: u32;
    pub const LOCALHOST: Ipv4Addr;
    pub const UNSPECIFIED: Ipv4Addr;
    pub const BROADCAST: Ipv4Addr;

    pub fn new(a: u8, b: u8, c: u8, d: u8) -> Ipv4Addr { Ipv4Addr::from_octets([a, b, c, d]) }
    #[lisp = "ipv4-octets"]
    pub fn octets(&self) -> [u8; 4];
    #[lisp = "ipv4-from-octets"]
    pub fn from_octets(octets: [u8; 4]) -> Ipv4Addr;
    pub fn to_bits(self) -> u32;
    pub fn from_bits(bits: u32) -> Ipv4Addr;

    pub fn is_unspecified(&self) -> bool { self.to_bits() == 0 }
    pub fn is_loopback(&self) -> bool { self.octets()[0] == 127 }
    pub fn is_private(&self) -> bool {
        matches!(self.octets(), [10, ..] | [172, 16..=31, ..] | [192, 168, ..])
    }
    pub fn is_link_local(&self) -> bool { matches!(self.octets(), [169, 254, ..]) }
    pub fn is_multicast(&self) -> bool { matches!(self.octets(), [224..=239, ..]) }
    pub fn is_broadcast(&self) -> bool { self.to_bits() == u32::MAX }
    pub fn is_documentation(&self) -> bool {
        matches!(self.octets(), [192, 0, 2, _] | [198, 51, 100, _] | [203, 0, 113, _])
    }
    pub fn to_ipv6_compatible(&self) -> Ipv6Addr { Ipv6Addr::from_bits(self.to_bits() as u128) }
    pub fn to_ipv6_mapped(&self) -> Ipv6Addr {
        Ipv6Addr::from_bits(0xffff_0000_0000 | self.to_bits() as u128)
    }

    unsupported! { fn is_benchmarking, is_global, is_reserved, is_shared; }
}

// ------------------------------------------------------------------
// An address of IPv6

impl Ipv6Addr {
    pub const BITS: u32;
    pub const LOCALHOST: Ipv6Addr;
    pub const UNSPECIFIED: Ipv6Addr;

    pub fn new(a: u16, b: u16, c: u16, d: u16, e: u16, f: u16, g: u16, h: u16) -> Ipv6Addr {
        Ipv6Addr::from_segments([a, b, c, d, e, f, g, h])
    }
    #[lisp = "ipv6-segments"]
    pub fn segments(&self) -> [u16; 8];
    #[lisp = "ipv6-from-segments"]
    pub fn from_segments(segments: [u16; 8]) -> Ipv6Addr;
    #[lisp = "ipv6-octets"]
    pub fn octets(&self) -> [u8; 16];
    #[lisp = "ipv6-from-octets"]
    pub fn from_octets(octets: [u8; 16]) -> Ipv6Addr;
    pub fn to_bits(self) -> u128;
    pub fn from_bits(bits: u128) -> Ipv6Addr;

    pub fn is_unspecified(&self) -> bool { self.to_bits() == 0 }
    pub fn is_loopback(&self) -> bool { self.to_bits() == 1 }
    pub fn is_multicast(&self) -> bool { self.segments()[0] >= 0xff00 }
    pub fn is_unique_local(&self) -> bool { self.segments()[0] & 0xfe00 == 0xfc00 }
    pub fn is_unicast_link_local(&self) -> bool { self.segments()[0] & 0xffc0 == 0xfe80 }
    pub fn to_ipv4_mapped(&self) -> Option<Ipv4Addr> {
        let bits = self.to_bits();
        if bits >> 32 == 0xffff { Some(Ipv4Addr::from_bits(bits as u32)) } else { None }
    }
    pub fn to_ipv4(&self) -> Option<Ipv4Addr> {
        let bits = self.to_bits();
        match bits >> 32 {
            0 | 0xffff => Some(Ipv4Addr::from_bits(bits as u32)),
            _ => None,
        }
    }
    pub fn to_canonical(&self) -> IpAddr {
        match self.to_ipv4_mapped() {
            Some(inner) => IpAddr::V4(inner),
            None => IpAddr::V6(*self),
        }
    }

    unsupported! {
        fn is_benchmarking, is_documentation, is_global, is_ipv4_mapped, is_unicast,
            is_unicast_global, multicast_scope;
    }
}

// ------------------------------------------------------------------
// One of the two

impl IpAddr {
    pub fn is_ipv4(&self) -> bool { matches!(self, IpAddr::V4(_)) }
    pub fn is_ipv6(&self) -> bool { matches!(self, IpAddr::V6(_)) }
    pub fn is_unspecified(&self) -> bool {
        match self {
            IpAddr::V4(ip) => ip.is_unspecified(),
            IpAddr::V6(ip) => ip.is_unspecified(),
        }
    }
    pub fn is_loopback(&self) -> bool {
        match self {
            IpAddr::V4(ip) => ip.is_loopback(),
            IpAddr::V6(ip) => ip.is_loopback(),
        }
    }
    pub fn is_multicast(&self) -> bool {
        match self {
            IpAddr::V4(ip) => ip.is_multicast(),
            IpAddr::V6(ip) => ip.is_multicast(),
        }
    }
    pub fn to_canonical(&self) -> IpAddr {
        match self {
            IpAddr::V4(_) => *self,
            IpAddr::V6(ip) => ip.to_canonical(),
        }
    }

    unsupported! { fn as_octets, is_benchmarking, is_documentation, is_global; }
}

// ------------------------------------------------------------------
// An address and a port

impl SocketAddrV4 {
    #[lisp = "socket-v4-new"]
    pub fn new(ip: Ipv4Addr, port: u16) -> SocketAddrV4;
    #[lisp = "socket-v4-ip"]
    pub fn ip(&self) -> &Ipv4Addr;
    #[lisp = "socket-v4-port"]
    pub fn port(&self) -> u16;
    pub fn set_ip(&mut self, ip: Ipv4Addr) { *self = SocketAddrV4::new(ip, self.port()); }
    pub fn set_port(&mut self, port: u16) { *self = SocketAddrV4::new(*self.ip(), port); }
}

impl SocketAddrV6 {
    #[lisp = "socket-v6-new"]
    pub fn new(ip: Ipv6Addr, port: u16, flowinfo: u32, scope_id: u32) -> SocketAddrV6;
    #[lisp = "socket-v6-ip"]
    pub fn ip(&self) -> &Ipv6Addr;
    #[lisp = "socket-v6-port"]
    pub fn port(&self) -> u16;
    #[lisp = "socket-v6-flow-info"]
    pub fn flowinfo(&self) -> u32;
    #[lisp = "socket-v6-scope-id"]
    pub fn scope_id(&self) -> u32;
    pub fn set_ip(&mut self, ip: Ipv6Addr) {
        *self = SocketAddrV6::new(ip, self.port(), self.flowinfo(), self.scope_id());
    }
    pub fn set_port(&mut self, port: u16) {
        *self = SocketAddrV6::new(*self.ip(), port, self.flowinfo(), self.scope_id());
    }
    pub fn set_flowinfo(&mut self, flowinfo: u32) {
        *self = SocketAddrV6::new(*self.ip(), self.port(), flowinfo, self.scope_id());
    }
    pub fn set_scope_id(&mut self, scope_id: u32) {
        *self = SocketAddrV6::new(*self.ip(), self.port(), self.flowinfo(), scope_id);
    }
}

impl SocketAddr {
    #[lisp = "socket-addr-new"]
    pub fn new(ip: IpAddr, port: u16) -> SocketAddr;
    pub fn ip(&self) -> IpAddr {
        match self {
            SocketAddr::V4(at) => IpAddr::V4(*at.ip()),
            SocketAddr::V6(at) => IpAddr::V6(*at.ip()),
        }
    }
    pub fn port(&self) -> u16 {
        match self {
            SocketAddr::V4(at) => at.port(),
            SocketAddr::V6(at) => at.port(),
        }
    }
    // (one of the other kind has neither flow information nor a scope)
    pub fn set_ip(&mut self, ip: IpAddr) { *self = SocketAddr::new(ip, self.port()); }
    pub fn set_port(&mut self, port: u16) {
        match self {
            SocketAddr::V4(at) => at.set_port(port),
            SocketAddr::V6(at) => at.set_port(port),
        }
    }
    pub fn is_ipv4(&self) -> bool { matches!(self, SocketAddr::V4(_)) }
    pub fn is_ipv6(&self) -> bool { matches!(self, SocketAddr::V6(_)) }
}

// ------------------------------------------------------------------
// What an address is made from: each impl names what makes it

#[lisp = "ipv4-from-octets"]
impl From<[u8; 4]> for Ipv4Addr {}
#[lisp = "identity"]
impl From<u32> for Ipv4Addr {}
#[lisp = "identity"]
impl From<Ipv4Addr> for u32 {}
#[lisp = "ipv6-from-octets"]
impl From<[u8; 16]> for Ipv6Addr {}
#[lisp = "ipv6-from-segments"]
impl From<[u16; 8]> for Ipv6Addr {}
#[lisp = "identity"]
impl From<u128> for Ipv6Addr {}
#[lisp = "identity"]
impl From<Ipv6Addr> for u128 {}
#[lisp = "make-ip-addr-v4"]
impl From<Ipv4Addr> for IpAddr {}
#[lisp = "make-ip-addr-v6"]
impl From<Ipv6Addr> for IpAddr {}
#[lisp = "ip-from-octets"]
impl From<[u8; 4]> for IpAddr {}
#[lisp = "ip-from-octets"]
impl From<[u8; 16]> for IpAddr {}
#[lisp = "ip-from-segments"]
impl From<[u16; 8]> for IpAddr {}
#[lisp = "make-socket-addr-v4"]
impl From<SocketAddrV4> for SocketAddr {}
#[lisp = "make-socket-addr-v6"]
impl From<SocketAddrV6> for SocketAddr {}
// (of a pair: FIND-CONVERSION says how)
impl<I: Into<IpAddr>> From<(I, u16)> for SocketAddr {}

#[lisp = "ipv4-from-str"]
impl FromStr for Ipv4Addr { type Err = AddrParseError; }
#[lisp = "ipv6-from-str"]
impl FromStr for Ipv6Addr { type Err = AddrParseError; }
#[lisp = "ip-from-str"]
impl FromStr for IpAddr { type Err = AddrParseError; }
#[lisp = "socket-v4-from-str"]
impl FromStr for SocketAddrV4 { type Err = AddrParseError; }
#[lisp = "socket-v6-from-str"]
impl FromStr for SocketAddrV6 { type Err = AddrParseError; }
#[lisp = "socket-addr-from-str"]
impl FromStr for SocketAddr { type Err = AddrParseError; }

impl PartialEq<Ipv4Addr> for IpAddr {}
impl PartialEq<Ipv6Addr> for IpAddr {}
impl PartialEq<IpAddr> for Ipv4Addr {}
impl PartialEq<IpAddr> for Ipv6Addr {}
impl PartialOrd<Ipv4Addr> for IpAddr {}
impl PartialOrd<Ipv6Addr> for IpAddr {}
impl PartialOrd<IpAddr> for Ipv4Addr {}
impl PartialOrd<IpAddr> for Ipv6Addr {}

// ------------------------------------------------------------------
// What may stand where an address is wanted

#[std]
pub trait ToSocketAddrs {
    type Iter: Iterator<Item = SocketAddr>;
    fn to_socket_addrs(&self) -> io::Result<Self::Iter>;
}

macro_rules! to_socket_addrs {
    ($($ty:ty),+) => {
        $( impl ToSocketAddrs for $ty { type Iter = crate::vec::IntoIter<SocketAddr>; } )+
    };
}
to_socket_addrs!(SocketAddr, SocketAddrV4, SocketAddrV6, str, crate::string::String);
to_socket_addrs!((IpAddr, u16), (Ipv4Addr, u16), (Ipv6Addr, u16));
to_socket_addrs!((&str, u16), (crate::string::String, u16), &[SocketAddr]);
impl<T: ToSocketAddrs + ?Sized> ToSocketAddrs for &T { type Iter = T::Iter; }

// ------------------------------------------------------------------
// A connection, and what waits for one

#[std]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Shutdown {
    Read,
    Write,
    Both,
}

#[lisp = "tcp-connect"]
fn connect_to_first(addrs: crate::vec::Vec<SocketAddr>) -> io::Result<TcpStream>;
#[lisp = "tcp-bind"]
fn bind_to_first(addrs: crate::vec::Vec<SocketAddr>) -> io::Result<TcpListener>;

impl TcpStream {
    pub fn connect<A: ToSocketAddrs>(addr: A) -> io::Result<TcpStream> {
        connect_to_first(addr.to_socket_addrs()?.collect())
    }
    #[lisp = "tcp-connect-timeout"]
    pub fn connect_timeout(addr: &SocketAddr, timeout: Duration) -> io::Result<TcpStream>;
    #[lisp = "tcp-peer-addr"]
    pub fn peer_addr(&self) -> io::Result<SocketAddr>;
    #[lisp = "tcp-local-addr"]
    pub fn local_addr(&self) -> io::Result<SocketAddr>;
    #[lisp = "tcp-shutdown"]
    pub fn shutdown(&self, how: Shutdown) -> io::Result<()>;
    #[lisp = "tcp-try-clone"]
    pub fn try_clone(&self) -> io::Result<TcpStream>;
    #[lisp = "tcp-peek"]
    pub fn peek(&self, buf: &mut [u8]) -> io::Result<usize>;
    #[lisp = "tcp-set-read-timeout"]
    pub fn set_read_timeout(&self, dur: Option<Duration>) -> io::Result<()>;
    #[lisp = "tcp-set-write-timeout"]
    pub fn set_write_timeout(&self, dur: Option<Duration>) -> io::Result<()>;
    #[lisp = "tcp-read-timeout"]
    pub fn read_timeout(&self) -> io::Result<Option<Duration>>;
    #[lisp = "tcp-write-timeout"]
    pub fn write_timeout(&self) -> io::Result<Option<Duration>>;
    #[lisp = "tcp-set-nodelay"]
    pub fn set_nodelay(&self, nodelay: bool) -> io::Result<()>;
    #[lisp = "tcp-nodelay"]
    pub fn nodelay(&self) -> io::Result<bool>;
    #[lisp = "tcp-set-ttl"]
    pub fn set_ttl(&self, ttl: u32) -> io::Result<()>;
    #[lisp = "tcp-ttl"]
    pub fn ttl(&self) -> io::Result<u32>;
    #[lisp = "tcp-take-error"]
    pub fn take_error(&self) -> io::Result<Option<io::Error>>;
    #[lisp = "tcp-set-nonblocking"]
    pub fn set_nonblocking(&self, nonblocking: bool) -> io::Result<()>;
}

impl TcpListener {
    pub fn bind<A: ToSocketAddrs>(addr: A) -> io::Result<TcpListener> {
        bind_to_first(addr.to_socket_addrs()?.collect())
    }
    #[lisp = "tcp-local-addr"]
    pub fn local_addr(&self) -> io::Result<SocketAddr>;
    #[lisp = "tcp-try-clone"]
    pub fn try_clone(&self) -> io::Result<TcpListener>;
    #[lisp = "tcp-accept"]
    pub fn accept(&self) -> io::Result<(TcpStream, SocketAddr)>;
    #[lisp = "tcp-incoming"]
    pub fn incoming(&self) -> Incoming<'_>;
    #[lisp = "tcp-set-ttl"]
    pub fn set_ttl(&self, ttl: u32) -> io::Result<()>;
    #[lisp = "tcp-ttl"]
    pub fn ttl(&self) -> io::Result<u32>;
    #[lisp = "tcp-take-error"]
    pub fn take_error(&self) -> io::Result<Option<io::Error>>;
    #[lisp = "tcp-set-nonblocking"]
    pub fn set_nonblocking(&self, nonblocking: bool) -> io::Result<()>;
}

#[std]
pub type Incoming<'a> = crate::vec::IntoIter<io::Result<TcpStream>>;

#[std] #[unsupported] pub struct UdpSocket;
