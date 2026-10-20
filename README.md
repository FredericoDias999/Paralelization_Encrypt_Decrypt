# To compile Cifra.cpp

g++ -std=c++17 cifra.cpp -o cifra \
  -I$(brew --prefix openssl@3)/include \
  -L$(brew --prefix openssl@3)/lib \
  -lcrypto
