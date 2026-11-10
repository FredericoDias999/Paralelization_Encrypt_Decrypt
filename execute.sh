OUT=results.csv
echo "language,run,time_ms" > "$OUT"

now_ms() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time*1000'; }

run_timed() {   # usage: run_timed <language> <run#> <command...>
    local lang=$1 run=$2; shift 2
    local t
    t=$("$@" | sed -n 's/^Time: \([0-9.]*\)ms.*/\1/p' | tail -1)
    echo "$lang,$run,$t" >> "$OUT"
}

g++ -O2 -std=c++17 cifra.cpp -o cifra \
    -I$(brew --prefix openssl)/include \
    -L$(brew --prefix openssl)/lib -lcrypto || exit 1
for ((i = 1; i <= 30; i++)); do run_timed "C++" $i ./cifra; done

javac *.java
for ((i = 1; i <= 30; i++)); do run_timed "Java" $i java Cifra; done

cargo build --release || exit 1
for ((i = 1; i <= 30; i++)); do run_timed "Rust" $i ./target/release/cifra; done

rm *.class *.lock ./cifra *.enc
rm -r target/