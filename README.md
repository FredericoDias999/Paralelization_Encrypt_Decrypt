# Figure out what is the best number of iterations for java to run

chmod +x test_for_warmup.bash

./test_for_warmup.bash

    python3 -m venv venv

    source venv/bin/activate (for Mac/Linux)

    venv\Scripts\activate (for Windows)

    pip install -r requirements.txt

python3 results.py

## To generate the PDF files

python3 generate_pdfs.py

### To compile all of them in one go

chmod +x execute.sh

./execute.sh

#### To execute just one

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
