// The addresses of std::net: made, read from text, shown, compared, matched.
use std::collections::{BTreeSet, HashMap};
use std::net::{
    AddrParseError, IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, SocketAddrV4, SocketAddrV6,
};
use std::net::{Shutdown, ToSocketAddrs};
use std::str::FromStr;

fn read<T: FromStr<Err = AddrParseError> + std::fmt::Display>(texts: &[&str]) {
    for text in texts {
        match text.parse::<T>() {
            Ok(address) => println!("{:?} is {}", text, address),
            Err(e) => println!("{:?}: {} {:?}", text, e, e),
        }
    }
}

fn kind(ip: IpAddr) -> &'static str {
    match ip {
        IpAddr::V4(v4) if v4.is_loopback() => "this machine",
        IpAddr::V4(v4) => match v4.octets() {
            [10, ..] | [192, 168, _, _] => "at home",
            [_, _, _, 255] => "everyone",
            _ => "abroad",
        },
        IpAddr::V6(v6) if v6.segments()[0] == 0xfe80 => "on this wire",
        IpAddr::V6(_) => "far off",
    }
}

fn v4() {
    let berth = Ipv4Addr::new(10, 1, 2, 3);
    println!(
        "{} {:?} {:?} {}",
        berth,
        berth,
        berth.octets(),
        u32::from(berth)
    );
    println!("[{:>12}] [{:<12}] [{:^12?}]", berth, berth, berth);
    println!(
        "{} {}",
        Ipv4Addr::from(3232235777u32),
        Ipv4Addr::from([1, 2, 3, 4])
    );
    println!(
        "{} {} {}",
        Ipv4Addr::LOCALHOST,
        Ipv4Addr::UNSPECIFIED,
        Ipv4Addr::BROADCAST
    );
    println!("{} {:?}", berth.to_bits(), Ipv4Addr::from_bits(1) < berth);
    for text in [
        "127.0.0.1",
        "10.0.0.1",
        "172.16.9.9",
        "172.32.0.1",
        "192.168.1.1",
        "169.254.3.4",
        "224.0.0.251",
        "255.255.255.255",
        "0.0.0.0",
        "192.0.2.7",
        "8.8.8.8",
    ] {
        let ip: Ipv4Addr = text.parse().unwrap();
        println!(
            "{:15} {} {} {} {} {} {} {}",
            ip,
            ip.is_loopback(),
            ip.is_private(),
            ip.is_link_local(),
            ip.is_multicast(),
            ip.is_broadcast(),
            ip.is_unspecified(),
            ip.is_documentation()
        );
    }
    println!("{} {}", berth.to_ipv6_mapped(), berth.to_ipv6_compatible());
}

fn v6() {
    let deep = Ipv6Addr::new(0x2001, 0xdb8, 0, 0, 1, 0, 0, 0xff);
    println!("{} {:?} {:x?}", deep, deep.segments(), deep.octets());
    println!("[{:>24}] [{:<24}]", deep, deep);
    for segments in [
        [0, 0, 0, 0, 0, 0, 0, 0],
        [0, 0, 0, 0, 0, 0, 0, 1],
        [1, 0, 0, 0, 0, 0, 0, 0],
        [1, 0, 2, 0, 3, 0, 4, 0],
        [1, 0, 0, 2, 0, 0, 0, 3],
        [0, 0, 1, 1, 1, 1, 0, 0],
        [0, 0, 0, 0, 0, 0xffff, 0x0102, 0x0304],
        [0, 0, 0, 0, 0, 0, 0x0102, 0x0304],
        [0xfe80, 0, 0, 0, 0xabcd, 1, 2, 3],
        [0xff02, 0, 0, 0, 0, 0, 0, 0xfb],
        [0xfc00, 1, 2, 3, 4, 5, 6, 7],
    ] {
        let ip = Ipv6Addr::from(segments);
        println!(
            "{} {} {} {} {:?} {:?}",
            ip,
            ip.is_loopback(),
            ip.is_unspecified(),
            ip.is_multicast(),
            ip.to_ipv4(),
            ip.to_ipv4_mapped()
        );
    }
    println!(
        "{} {}",
        u128::from(Ipv6Addr::LOCALHOST),
        Ipv6Addr::from(1u128 << 100)
    );
    println!("{}", Ipv6Addr::UNSPECIFIED == Ipv6Addr::from([0u8; 16]));
}

fn text() {
    read::<Ipv4Addr>(&[
        "1.2.3.4",
        "1.2.3",
        "1.2.3.4.5",
        "1.2.3.256",
        "01.2.3.4",
        "0.0.0.0",
        "1.2.3.4 ",
        "",
        "a.b.c.d",
        "1..2.3",
        "1.2.3.0004",
    ]);
    read::<Ipv6Addr>(&[
        "::",
        "::1",
        "1::",
        "1:2:3:4:5:6:7:8",
        "1:2:3:4:5:6:7",
        "1::2::3",
        "::ffff:1.2.3.4",
        "FE80::Ab",
        "1:2:3:4:5:6:7::",
        "::1:2:3:4:5:6:7",
        "1:2:3:4:5:6:1.2.3.4",
        "12345::",
        ":1",
        "1:",
        "::g",
        "1::2:3:4:5:6:7:8",
        "::1.2.3.4:5",
        "00001::",
    ]);
    read::<IpAddr>(&["1.2.3.4", "::1", "localhost", "1.2.3.4:5"]);
    read::<SocketAddrV4>(&[
        "1.2.3.4:80",
        "1.2.3.4",
        "1.2.3.4:65536",
        "1.2.3.4:",
        "1.2.3.4:080",
        "[::1]:80",
    ]);
    read::<SocketAddrV6>(&[
        "[::1]:80",
        "::1:80",
        "[::1]",
        "[::1%7]:80",
        "[fe80::1%4294967296]:1",
        "[1.2.3.4]:80",
    ]);
    read::<SocketAddr>(&["1.2.3.4:80", "[::1]:80", "host:80", "[::1%7]:9092"]);
    println!("{:?}", "x".parse::<IpAddr>().map_err(|e| e.to_string()));
    let failed: Result<SocketAddr, Box<dyn std::error::Error>> =
        "x:1".parse().map_err(|e: AddrParseError| e.into());
    println!("{}", failed.unwrap_err());
}

fn sockets() {
    let mut quay = SocketAddr::from(([127, 0, 0, 1], 9092));
    println!(
        "{} {:?} {} {} {}",
        quay,
        quay,
        quay.ip(),
        quay.port(),
        quay.is_ipv4()
    );
    quay.set_port(80);
    println!("{}", quay);
    quay.set_ip(IpAddr::V6(Ipv6Addr::LOCALHOST));
    println!("{} {} [{:>14}] [{:<14?}]", quay, quay.is_ipv6(), quay, quay);
    let mut deep = SocketAddrV6::new(Ipv6Addr::LOCALHOST, 53, 5, 7);
    println!(
        "{} {} {} {} {}",
        deep,
        deep.ip(),
        deep.port(),
        deep.flowinfo(),
        deep.scope_id()
    );
    deep.set_scope_id(0);
    deep.set_flowinfo(1);
    deep.set_port(54);
    println!(
        "{:?} {}",
        deep,
        deep == SocketAddrV6::new(Ipv6Addr::LOCALHOST, 54, 0, 0)
    );
    let mut near = SocketAddrV4::new(Ipv4Addr::LOCALHOST, 1);
    near.set_ip(Ipv4Addr::new(9, 9, 9, 9));
    println!("{} {}", near, near.ip());
    if let SocketAddr::V4(inner) = SocketAddr::from(near) {
        println!("{:?} {}", inner, inner == near);
    }
    println!("{}", SocketAddr::new(IpAddr::from([1, 1, 1, 1]), 443));
    println!("{:?}", SocketAddr::from((Ipv6Addr::LOCALHOST, 1)));
}

fn together() {
    let ips: Vec<IpAddr> = [
        "::2",
        "9.9.9.9",
        "::1",
        "10.0.0.1",
        "127.0.0.1",
        "fe80::1",
        "1.1.1.255",
    ]
    .iter()
    .map(|text| text.parse().unwrap())
    .collect();
    for ip in &ips {
        println!(
            "{} is {} {} {}",
            ip,
            kind(*ip),
            ip.is_loopback(),
            ip.is_ipv4()
        );
    }
    println!("{:?}", ips.iter().collect::<BTreeSet<_>>());
    println!("{:?} {:?}", ips.iter().max(), ips.iter().min());
    let mut seen: HashMap<IpAddr, u32> = HashMap::new();
    for ip in ips.iter().chain(&ips[..3]) {
        *seen.entry(*ip).or_default() += 1;
    }
    println!("{} {}", seen.len(), seen[&ips[0]]);
    let mut doors = vec![
        SocketAddr::from(([2, 0, 0, 1], 5)),
        "1.0.0.1:9".parse().unwrap(),
        "[::]:1".parse().unwrap(),
    ];
    doors.sort();
    println!("{:?}", doors);
    println!("{:?}", Ipv4Addr::LOCALHOST == IpAddr::from([127, 0, 0, 1]));
    println!("{:?} {:?}", Some(ips[1]), (ips[2], 5));
    println!("{:#?}", Some(doors[0]));
}

fn found() -> std::io::Result<()> {
    println!(
        "{:?}",
        "127.0.0.1:80".to_socket_addrs()?.collect::<Vec<_>>()
    );
    println!("{:?}", ("::1", 80).to_socket_addrs()?.next());
    println!(
        "{:?}",
        (String::from("10.0.0.7"), 1).to_socket_addrs()?.len()
    );
    println!("{:?}", (Ipv4Addr::LOCALHOST, 7).to_socket_addrs()?.next());
    let some = [
        SocketAddr::from(([1, 2, 3, 4], 5)),
        SocketAddr::from(([5, 6, 7, 8], 9)),
    ];
    println!(
        "{:?}",
        (&some[..])
            .to_socket_addrs()?
            .map(|at| at.port())
            .sum::<u16>()
    );
    for wrong in ["127.0.0.1", "127.0.0.1:x", "127.0.0.1:70000"] {
        println!("{:?}", wrong.to_socket_addrs().map(|_| ()));
    }
    println!("{:?} {}", Shutdown::Both, Shutdown::Read == Shutdown::Write);
    Ok(())
}

fn main() -> std::io::Result<()> {
    v4();
    v6();
    text();
    sockets();
    together();
    found()
}
