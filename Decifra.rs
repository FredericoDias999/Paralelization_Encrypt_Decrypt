use aes::Aes128;
use ctr::cipher::{KeyIvInit, StreamCipher, StreamCipherSeek};
use std::fs::{self, File, OpenOptions};
use std::os::unix::fs::FileExt;
use std::thread;
use std::time::Instant;

type Aes128Ctr = ctr::Ctr128BE<Aes128>;

const BLOCK: u64 = 16;
const BUF_SIZE: usize = 1 << 20;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let key = fs::read("key_rust.bin")?;

    let t = Instant::now();
    decrypt_with_ctr("1.pdf_rust.enc", &key)?;
    println!("Time: {}ms", t.elapsed().as_secs_f64() * 1000.0);
    Ok(())
}

fn decrypt_with_ctr(path: &str, key: &[u8]) -> std::io::Result<()> {
    let n_cores = thread::available_parallelism()?.get() as u64;

    let input = File::open(path)?;
    let output = OpenOptions::new()
        .write(true).create(true).truncate(true)
        .open("1_dec_rust.pdf")?;

    let len = input.metadata()?.len();
    let mut iv = [0u8; 16];
    input.read_exact_at(&mut iv, 0)?; // errors out if len < 16

    let total_blocks = (len - 1) / BLOCK;
    let base_blocks = total_blocks / n_cores;
    let extra = total_blocks % n_cores;

    thread::scope(|s| {
        let mut handles = Vec::new();
        let mut start = 0u64;
        for i in 0..n_cores {
            let n_blocks = base_blocks + if i < extra { 1 } else { 0 };
            let start_byte = start * BLOCK;
            let end_byte = (len - BLOCK).min((start + n_blocks) * BLOCK);
            start += n_blocks;

            let (input, output) = (&input, &output);
            handles.push(s.spawn(move || {
                decrypt_range(input, output, key, &iv, start_byte, end_byte)
            }));
        }
        handles.into_iter().try_for_each(|h| h.join().unwrap())
    })
}

fn decrypt_range(
    input: &File, output: &File, key: &[u8], iv: &[u8; 16],
    start: u64, end: u64,
) -> std::io::Result<()> {
    if start >= end {
        return Ok(());
    }

    let mut cipher = Aes128Ctr::new_from_slices(key, iv).expect("key must be 16 bytes");
    cipher.seek(start);

    let mut buf = vec![0u8; BUF_SIZE];
    let mut pos = start;
    while pos < end {
        let want = BUF_SIZE.min((end - pos) as usize);
        let n = input.read_at(&mut buf[..want], pos + BLOCK)?;
        if n == 0 {
            break;
        }
        cipher.apply_keystream(&mut buf[..n]);
        output.write_all_at(&buf[..n], pos)?;
        pos += n as u64;
    }
    Ok(())
}