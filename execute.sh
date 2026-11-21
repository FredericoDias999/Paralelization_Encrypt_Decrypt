#!/bin/bash
set -e

OUT=results_exec.csv
echo "phase,language,run,time_ms" > "$OUT"

run_timed() {
    local phase=$1 lang=$2 run=$3; shift 3
    local t
    t=$("$@" | sed -n 's/^Time: \([0-9.]*\)ms.*/\1/p' | tail -1)
    echo "$phase,$lang,$run,$t" >> "$OUT"
}

SSL=$(brew --prefix openssl@3)
g++ -O2 -std=c++17 cifra.cpp   -o cifra_cpp   -I$SSL/include -L$SSL/lib -lcrypto -pthread
g++ -O2 -std=c++17 decifra.cpp -o decifra_cpp -I$SSL/include -L$SSL/lib -lcrypto -pthread
javac *.java
cargo build --release --bin cifra
cargo build --release --bin decifra

N=30

shuffled() { for n in 0 1 2; do for ((k = 0; k < N; k++)); do echo $n; done; done | sort -R; }

i=0
for r in $(shuffled); do
    i=$((i + 1))
    case $r in
        0) run_timed encrypt Java $i java Cifra ;;
        1) run_timed encrypt Rust $i ./target/release/cifra ;;
        2) run_timed encrypt C++  $i ./cifra_cpp ;;
    esac
done

i=0
for r in $(shuffled); do
    i=$((i + 1))
    case $r in
        0) run_timed decrypt Java $i java Decifra ;;
        1) run_timed decrypt Rust $i ./target/release/decifra ;;
        2) run_timed decrypt C++  $i ./decifra_cpp ;;
    esac
done

rm -f *.class *.lock cifra_cpp decifra_cpp *.enc 1_dec_*.pdf key_*.bin
rm -rf target/