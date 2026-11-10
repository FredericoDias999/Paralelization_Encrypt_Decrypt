
g++ -O2 -std=c++17 cifra.cpp -o cifra \
    -I$(brew --prefix openssl)/include \
    -L$(brew --prefix openssl)/lib -lcrypto || exit 1

echo "C++ Encryption execution times"

for ((i = 0; i < 30; i++)); do
    ./cifra
done

javac *.java
echo "Java Encryption execution times"

for ((i = 0; i < 30; i++)); do
    java Cifra
done

cargo build --release || exit 1

echo "Rust Encryption execution times"

for ((i = 0; i < 30; i++)); do
    ./target/release/cifra
done

rm *.class *.lock ./cifra *.enc
rm -r target/
