//! A stand-in for the crate `crc`, with the one sum that Kafka's messages
//! have: the CRC-32 of zip files and of Ethernet.

use std::marker::PhantomData;

/// Which sum: there is one.
pub struct Algorithm;

pub const CRC_32_ISO_HDLC: Algorithm = Algorithm;

/// What a byte does to the sum, for each of the 256.
static STEPS: [u32; 256] = steps();

const fn steps() -> [u32; 256] {
    let mut steps = [0; 256];
    let mut byte = 0;
    while byte < 256 {
        let mut sum = byte as u32;
        let mut bit = 0;
        while bit < 8 {
            let out = sum & 1;
            sum >>= 1;
            if out == 1 {
                sum ^= 0xEDB8_8320; // the polynomial, with its bits in reverse
            }
            bit += 1;
        }
        steps[byte] = sum;
        byte += 1;
    }
    steps
}

pub struct Crc<W>(PhantomData<W>);

impl Crc<u32> {
    pub fn new(_: &Algorithm) -> Self {
        Crc(PhantomData)
    }

    pub fn checksum(&self, bytes: &[u8]) -> u32 {
        let mut sum = u32::MAX;
        for byte in bytes {
            sum = STEPS[((sum ^ *byte as u32) & 0xFF) as usize] ^ (sum >> 8);
        }
        !sum
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_sum_that_every_table_of_them_gives() {
        assert_eq!(
            Crc::<u32>::new(&CRC_32_ISO_HDLC).checksum(b"123456789"),
            0xCBF4_3926
        );
    }
}
