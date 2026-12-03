OUT=results.csv

echo "phase,language,run,time_ms" > "$OUT"

javac Decifra.java

for ((i = 0; i < 100; i++)); do
    t=$(java Decifra | sed -E 's/[^0-9.]//g')
    echo "encrypt,Java,$i,$t" >> "$OUT"
done