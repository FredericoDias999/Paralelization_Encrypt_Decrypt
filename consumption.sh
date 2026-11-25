sudo -v
( while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
KEEPALIVE=$!
trap 'sudo pkill -x powerjoular 2>/dev/null; kill $KEEPALIVE 2>/dev/null' EXIT
OUT="benchmark_results.csv"
echo "phase,language,run,power_consumption_J" > "$OUT"

start_powerjoular() {
    local file=$1
    sudo powerjoular -t -f "$file" &
    POWER_PID=$!
    sleep 2
}

stop_powerjoular() {
    sudo pkill -INT -x powerjoular
    for _ in {1..10}; do pgrep -x powerjoular >/dev/null || break; sleep 0.5; done
    sudo pkill -TERM -x powerjoular 2>/dev/null
    wait "$POWER_PID" 2>/dev/null || true
}


calculate_energy() {
    local file=$1

    awk -F',' '
    NR > 1 {
        energy += $3
    }
    END {
        printf "%.6f\n", energy
    }' "$file"
}

update_energy() {
    local phase=$1
    local language=$2
    local energy=$3

    awk -F',' -v OFS=',' \
        -v p="$phase" \
        -v l="$language" \
        -v e="$energy" '
        NR == 1 { print; next }

        $1 == p && $2 == l && $4 == "0" {
            $4 = e
        }

        { print }
    ' "$OUT" > "${OUT}.tmp"

    mv "${OUT}.tmp" "$OUT"
}

SSL=$(brew --prefix openssl@3)
g++ -O2 -std=c++17 cifra.cpp   -o cifra_cpp   -I$SSL/include -L$SSL/lib -lcrypto -pthread
g++ -O2 -std=c++17 decifra.cpp -o decifra_cpp -I$SSL/include -L$SSL/lib -lcrypto -pthread
javac *.java
cargo build --release --bin cifra
cargo build --release --bin decifra

start_powerjoular encrypt_power_java.csv

for((i = 0; i < 30; i++)); do
    output=$(timeout 600 java Cifra) || { echo "Java failed/timeout at run $i"; break; }
    echo "encrypt,Java,$i,0" >> "$OUT"
done
sleep 2
stop_powerjoular
batch_energy=$(calculate_energy "encrypt_power_java.csv")
avg_energy=$(awk -v e="$batch_energy" 'BEGIN {printf "%.8f", e/30}')
update_energy "encrypt" "Java" "$avg_energy"
start_powerjoular encrypt_power_cpp.csv
for((i = 0; i < 30; i++)); do
    output=$(./cifra_cpp) || {
        echo "C++ encryption failed at run $i"
        break
    }

    echo "encrypt,C++,$i,0" >> "$OUT"
done
sleep 2
stop_powerjoular
batch_energy=$(calculate_energy "encrypt_power_cpp.csv")
avg_energy=$(awk -v e="$batch_energy" 'BEGIN {printf "%.8f", e/30}')
update_energy "encrypt" "C++" "$avg_energy"
start_powerjoular encrypt_power_rust.csv
for((i = 0; i < 30; i++)); do
    output=$(./target/release/cifra) || {
        echo "C++ encryption failed at run $i"
        break
    }

    echo "encrypt,Rust,$i,0" >> "$OUT"
done
sleep 2
stop_powerjoular
batch_energy=$(calculate_energy "encrypt_power_rust.csv")
avg_energy=$(awk -v e="$batch_energy" 'BEGIN {printf "%.8f", e/30}')
update_energy "encrypt" "Rust" "$avg_energy"
start_powerjoular decrypt_power_java.csv
for((i = 0; i < 30; i++));do
    output=$(timeout 600 java Decifra) || { echo "Java failed/timeout at run $i"; break; }
    echo "decrypt,Java,$i,0" >> "$OUT"
done
sleep 2
stop_powerjoular
batch_energy=$(calculate_energy "decrypt_power_java.csv")
avg_energy=$(awk -v e="$batch_energy" 'BEGIN {printf "%.8f", e/30}')
update_energy "decrypt" "Java" "$avg_energy"
start_powerjoular decrypt_power_cpp.csv
for((i = 0; i < 30; i++));do
    output=$(./decifra_cpp) || {
        echo "C++ decryption failed at run $i"
        break
    }
    echo "decrypt,C++,$i,0" >> "$OUT"
done
sleep 2
stop_powerjoular
batch_energy=$(calculate_energy "decrypt_power_cpp.csv")
avg_energy=$(awk -v e="$batch_energy" 'BEGIN {printf "%.8f", e/30}')
update_energy "decrypt" "C++" "$avg_energy"
start_powerjoular decrypt_power_rust.csv
for((i = 0; i < 30; i++));do
    output=$(./target/release/decifra) || {
        echo "Rust decryption failed at run $i"
        break
    }
    echo "decrypt,Rust,$i,0" >> "$OUT"
done
sleep 2
stop_powerjoular
batch_energy=$(calculate_energy "decrypt_power_rust.csv")
avg_energy=$(awk -v e="$batch_energy" 'BEGIN {printf "%.8f", e/30}')
update_energy "decrypt" "Rust" "$avg_energy"

rm -f *.class *.lock cifra_cpp decifra_cpp *.enc key_*.bin decrypt_*.csv encrypt_*.csv
rm -rf target/
