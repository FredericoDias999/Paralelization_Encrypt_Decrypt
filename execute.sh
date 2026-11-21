#!/bin/bash
set -e
sudo -v

OUT=results_exec.csv
echo "phase,language,run,time_ms,peak_memory_bytes,peak_memory_MB" > "$OUT"


run_timed() {
    local phase=$1 lang=$2 run=$3
    shift 3

    local metrics time_ms memory_bytes memory_mb

    metrics=$(/usr/bin/time -l "$@" 2>&1)

    time_ms=$(printf '%s\n' "$metrics" |
        sed -n 's/^Time: \([0-9.]*\)ms.*/\1/p' | tail -1)

    memory_bytes=$(printf '%s\n' "$metrics" |
        awk '/maximum resident set size/ {print $1; exit}')

    memory_mb=$(awk -v b="$memory_bytes" \
        'BEGIN {printf "%.2f", b/1048576}')
    
    echo "$phase,$lang,$run,$time_ms,$memory_bytes,$memory_mb" >> "$OUT"
}

SSL=$(brew --prefix openssl@3)
g++ -O2 -std=c++17 cifra.cpp   -o cifra_cpp   -I$SSL/include -L$SSL/lib -lcrypto -pthread
g++ -O2 -std=c++17 decifra.cpp -o decifra_cpp -I$SSL/include -L$SSL/lib -lcrypto -pthread
javac *.java
cargo build --release --bin cifra
cargo build --release --bin decifra

N=30

shuffled() {
    local values=()
    local i j tmp

    for n in 0 1 2; do
        for ((k = 0; k < N; k++)); do
            values+=("$n")
        done
    done

    for ((i = ${#values[@]} - 1; i > 0; i--)); do
        j=$((RANDOM % (i + 1)))
        tmp=${values[i]}
        values[i]=${values[j]}
        values[j]=$tmp
    done

    printf '%s\n' "${values[@]}"
}

i=0
for r in $(shuffled); do
    i=$((i + 1))
    case $r in
        0) run_timed encrypt Java "$i" java Cifra ;;
        1) run_timed encrypt Rust "$i" ./target/release/cifra;;
        2) run_timed encrypt C++  "$i" ./cifra_cpp ;;
    esac
done

i=0
for r in $(shuffled); do
    i=$((i + 1))
    case $r in
        0) run_timed decrypt Java "$i" java Decifra ;;
        1) run_timed decrypt Rust "$i" ./target/release/decifra ;;
        2) run_timed decrypt C++  "$i" ./decifra_cpp ;;
    esac
done

{
    head -n 1 "$OUT"
    tail -n +2 "$OUT" |
        LC_ALL=C sort -t',' \
            -k1,1 \
            -k2,2 \
            -k3,3n
} > "${OUT}.tmp"

mv "${OUT}.tmp" "$OUT"

rm -f *.class *.lock cifra_cpp decifra_cpp *.enc 1_dec_*.pdf key_*.bin
rm -rf target/