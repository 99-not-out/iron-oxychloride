//! A stand-in for the crate `twox-hash`, with XXH32 alone. It says which
//! partition a key goes to, so it has to be the same hash.

use std::hash::Hasher;

const P1: u32 = 0x9E37_79B1;
const P2: u32 = 0x85EB_CA77;
const P3: u32 = 0xC2B2_AE3D;
const P4: u32 = 0x27D4_EB2F;
const P5: u32 = 0x1656_67B1;

#[derive(Debug, Clone, Default)]
pub struct XxHash32 {
    seen: Vec<u8>,
}

fn word(four: &[u8]) -> u32 {
    u32::from_le_bytes([four[0], four[1], four[2], four[3]])
}

fn mixed(sum: u32, with: u32, times: u32, turn: u32, then: u32) -> u32 {
    sum.wrapping_add(with.wrapping_mul(times))
        .rotate_left(turn)
        .wrapping_mul(then)
}

impl Hasher for XxHash32 {
    fn write(&mut self, bytes: &[u8]) {
        self.seen.extend_from_slice(bytes);
    }

    fn finish(&self) -> u64 {
        let stripes = self.seen.chunks_exact(16);
        let rest = stripes.remainder().chunks_exact(4);
        let last = rest.remainder();

        let mut sum = if self.seen.len() < 16 {
            P5
        } else {
            let mut lanes = [P1.wrapping_add(P2), P2, 0, 0u32.wrapping_sub(P1)];
            for stripe in stripes {
                for (lane, four) in lanes.iter_mut().zip(stripe.chunks_exact(4)) {
                    *lane = mixed(*lane, word(four), P2, 13, P1);
                }
            }
            lanes
                .iter()
                .zip([1, 7, 12, 18])
                .fold(0u32, |sum, (lane, turn)| {
                    sum.wrapping_add(lane.rotate_left(turn))
                })
        };
        sum = sum.wrapping_add(self.seen.len() as u32);
        for four in rest {
            sum = mixed(sum, word(four), P3, 17, P4);
        }
        for byte in last {
            sum = mixed(sum, *byte as u32, P5, 11, P1);
        }
        sum = (sum ^ (sum >> 15)).wrapping_mul(P2);
        sum = (sum ^ (sum >> 13)).wrapping_mul(P3);
        (sum ^ (sum >> 16)) as u64
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hash(text: &str) -> u64 {
        let mut hasher = XxHash32::default();
        hasher.write(text.as_bytes());
        hasher.finish()
    }

    #[test]
    fn what_xxh32_is_known_to_give() {
        assert_eq!(hash(""), 0x02CC_5D05);
        assert_eq!(hash("a"), 0x550D_7456);
        assert_eq!(hash("abc"), 0x32D1_53FF);
        assert_eq!(hash("Nobody inspects the spammish repetition"), 0xE229_3B2F);
    }
}
