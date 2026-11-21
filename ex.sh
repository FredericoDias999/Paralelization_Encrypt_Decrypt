OUT=results.csv
echo "language,run,time_ms" > "$OUT"

run_timed() {   # usage: run_timed <language> <run#> <command...>
    local lang=$1 run=$2; shift 2
    local t
    t=$("$@" | sed -n 's/^Time: \([0-9.]*\)ms.*/\1/p' | tail -1)
    echo "$lang,$run,$t" >> "$OUT"
}

javac *.java && for ((i=0; i<100; i++)); do run_timed "Java" $i java Decifra; done