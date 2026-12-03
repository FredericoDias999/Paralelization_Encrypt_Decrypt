sudo -v || exit 1
( while true; do sudo -n -v 2>/dev/null; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) &
KEEPALIVE=$!
trap 'sudo pkill -x powerjoular 2>/dev/null; kill $KEEPALIVE 2>/dev/null' EXIT

OUT="benchmark_results.csv"
echo "phase,language,run,power_consumption_J" > "$OUT"

RUNS=30
DURATION=10      # timer: sleep(1000ms) -> stop = true

# timer fires -> stop = true (bash runs the trap only after the current executable finishes,
# so an execution is never cut in half)
stop=0
trap 'stop=1' USR1

samples() {
    { wc -l < "$1"; } 2>/dev/null | tr -d ' '
}

if powerjoular -h 2>&1 | grep -q -- '-D'; then
    DELAY=0.1
    DELAY_OPT=(-D "$DELAY")
else
    DELAY=1     # fixed default interval of older builds
    DELAY_OPT=()
    echo "powerjoular has no -D option: using the default 1 s sampling interval" >&2
fi

start_powerjoular() {
    local file=$1

    # make sure no old instance is still running
    stop_powerjoular
    rm -f "$file"

    sudo powerjoular -t "${DELAY_OPT[@]}" -f "$file" >/dev/null &
    POWER_PID=$!

    # wait up to ~20 s for header + at least 2 samples
    local n
    for _ in {1..40}; do
        n=$(samples "$file")
        (( ${n:-0} >= 3 )) && return 0
        sleep 0.5
    done

    echo "PowerJoular produced no samples in $file after 20 s." >&2
    stop_powerjoular
    return 1
}

stop_powerjoular() {
    sudo pkill -INT -x powerjoular 2>/dev/null
    for _ in {1..10}; do pgrep -x powerjoular >/dev/null || break; sleep 0.5; done
    sudo pkill -TERM -x powerjoular 2>/dev/null
    wait "$POWER_PID" 2>/dev/null || true
}

# cumulative energy (J) written so far in the PowerJoular csv: sum of Total Power (col 3) * DELAY
read_energy() {
    local file=$1
    awk -F',' -v d="$DELAY" 'NR > 1 { e += $3 } END { printf "%.6f\n", e * d }' "$file"
}

# measure <phase> <language> <power_csv> <command...>
#   energy_init = read_energy
#   while (!stop) { <command>; count++ }
#   energy_find = read_energy
#   deltaEnergy = energy_find - energy_init
#   energyPerOp = deltaEnergy / count
measure() {
    local phase=$1 language=$2 file=$3
    shift 3

    for ((i = 0; i < RUNS; i++)); do
        until start_powerjoular "$file"; do
            echo "retrying PowerJoular start..." >&2
            sleep 2
        done

        # energy init (PowerJoular must already have flushed samples to the csv)
        if [[ $(awk 'END { print NR }' "$file" 2>/dev/null) -lt 2 ]]; then
            echo "No PowerJoular samples in $file at energy_init (csv not flushed?)." >&2
            stop_powerjoular
            return 1
        fi
        energy_init=$(read_energy "$file")

        # timer + counter loop
        stop=0
        count=0
        failed=0
        ( sleep "$DURATION"; kill -USR1 "$$" ) &
        TIMER=$!
        while (( !stop )); do
            "$@" >/dev/null || { failed=1; break; }
            count=$((count + 1))
        done
        kill "$TIMER" 2>/dev/null

        # energy find
        stop_powerjoular
        energy_find=$(read_energy "$file")

        if (( failed )) || (( count == 0 )); then
            echo "$language $phase failed at run $i"
            break
        fi

        delta_energy=$(awk -v f="$energy_find" -v s="$energy_init" 'BEGIN { printf "%.8f", f - s }')
        energy_per_op=$(awk -v e="$delta_energy" -v c="$count" 'BEGIN { printf "%.8f", e / c }')

        echo "$phase,$language,$i,$energy_per_op" >> "$OUT"
        echo "[$phase/$language] run $i: count=$count deltaEnergy=${delta_energy} J energyPerOp=${energy_per_op} J"
    done
}

SSL=$(brew --prefix openssl@3)
g++ -O2 -std=c++17 cifra.cpp   -o cifra_cpp   -I$SSL/include -L$SSL/lib -lcrypto -pthread
g++ -O2 -std=c++17 decifra.cpp -o decifra_cpp -I$SSL/include -L$SSL/lib -lcrypto -pthread
javac *.java
cargo build --release --bin cifra
cargo build --release --bin decifra

measure encrypt Java encrypt_power_java.csv timeout 600 java Cifra
measure encrypt C++  encrypt_power_cpp.csv  ./cifra_cpp
measure encrypt Rust encrypt_power_rust.csv ./target/release/cifra

measure decrypt Java decrypt_power_java.csv timeout 600 java Decifra
measure decrypt C++  decrypt_power_cpp.csv  ./decifra_cpp
measure decrypt Rust decrypt_power_rust.csv ./target/release/decifra

rm -f *.class *.lock cifra_cpp decifra_cpp *.enc key_*.bin decrypt_*.csv encrypt_*.csv
rm -rf target/