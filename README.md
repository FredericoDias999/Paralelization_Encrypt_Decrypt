# To generate the PDF files

python3 generate_pdfs.py

## To compile all of them in one go

chmod +x execute.sh

./execute.sh

### To execute just one

Java:

    javac *.java
    java Cifra
    java Decifra

C++:

    g++ -O2 -std=c++17 cifra.cpp -o cifra \
    -I$(brew --prefix openssl@3)/include \
    -L$(brew --prefix openssl@3)/lib \
    -lcrypto -pthread
    ./cifra

    g++ -O2 -std=c++17 decifra.cpp -o decifra \
    -I$(brew --prefix openssl@3)/include \
    -L$(brew --prefix openssl@3)/lib \
    -lcrypto -pthread
    ./decifra

Rust:

    cargo run --release --bin cifra
    cargo run --release --bin decifra
