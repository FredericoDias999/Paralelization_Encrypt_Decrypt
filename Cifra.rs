use std::error::Error;
use std::fs::{File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;
use std::thread;
use std::time::Instant;

use aes::Aes128;
use ctr::cipher::{KeyIvInit, StreamCipher, StreamCipherSeek};
use rand::rngs::OsRng;
use rand::RngCore;

type Aes128Ctr = ctr::Ctr128BE<Aes128>;
type BoxErr = Box<dyn Error + Send + Sync>;

const BLOCK: u64 = 16;
const BUF_SIZE: usize = 1 << 20;

fn encrypt_range(
    in_path: &str,
    out_path: &str,
    key: &[u8; 16],
    iv: &[u8; 16],
    start: u64,
    end: u64,
) -> Result<(), BoxErr> {
    if start >= end {
        return Ok(());
    }

    let mut input = File::open(in_path)?;
    let mut output = OpenOptions::new().write(true).open(out_path)?;

    let mut cipher = Aes128Ctr::new_from_slices(key, iv).map_err(|_| "invalid key/iv length")?;
    cipher.seek(start);

    input.seek(SeekFrom::Start(start))?;
    output.seek(SeekFrom::Start(start + BLOCK))?;

    let mut buf = vec![0u8; BUF_SIZE];
    let mut pos = start;
    while pos < end {
        let n = (end - pos).min(BUF_SIZE as u64) as usize;
        input.read_exact(&mut buf[..n])?;
        cipher.apply_keystream(&mut buf[..n]);
        output.write_all(&buf[..n])?;
        pos += n as u64;
    }
    output.flush()?;
    Ok(())
}

fn encrypt_with_ctr(in_path: &str, key: &[u8; 16], iv: &[u8; 16]) -> Result<(), BoxErr> {
    let n_cores = thread::available_parallelism().map(|n| n.get()).unwrap_or(1) as u64;
    let size = std::fs::metadata(in_path)?.len();
    let total_blocks = (size + BLOCK - 1) / BLOCK;
    let base_blocks = total_blocks / n_cores;
    let extra = total_blocks % n_cores;

    let file_name = Path::new(in_path)
        .file_name()
        .ok_or("invalid input path")?
        .to_string_lossy();
    let out_name = format!("{file_name}_rust.enc");
    let out_path: &str = &out_name;

    {
        let mut out = File::create(out_path)?;
        out.write_all(iv)?;
    }

    thread::scope(|s| {
        let mut handles = Vec::new();
        let mut start_block = 0u64;
        for i in 0..n_cores {
            let n_blocks = base_blocks + if i < extra { 1 } else { 0 };
            let start = start_block * BLOCK;
            let end = ((start_block + n_blocks) * BLOCK).min(size);
            start_block += n_blocks;

            handles.push(s.spawn(move || encrypt_range(in_path, out_path, key, iv, start, end)));
        }
        for h in handles {
            h.join().map_err(|_| BoxErr::from("thread panicked"))??;
        }
        Ok(())
    })
}

fn run() -> Result<(), BoxErr> {
    let mut key = [0u8; 16];
    let mut iv = [0u8; 16];
    OsRng.fill_bytes(&mut key);
    OsRng.fill_bytes(&mut iv);

    std::fs::write("key_rust.bin", key)?;

    let file = "1.pdf";

    let t0 = Instant::now();
    encrypt_with_ctr(file, &key, &iv)?;
    let ns = t0.elapsed().as_nanos();

    println!("Time: {}ms", ns as f64 / 1e6);
    Ok(())
}

fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1);
    }
}