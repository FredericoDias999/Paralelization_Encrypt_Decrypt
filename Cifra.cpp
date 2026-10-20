#include <chrono>
#include <openssl/rand.h>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

using Key = std::vector<unsigned char>;
Key generateKey(int bits);
void encryptWithCTR(const std::string& path, const Key& key);


static constexpr char ALGORITHM[] = "AES-256-GCM";

int main() {
    try {
        Key key = generateKey(128);
        std::string f = "";

        auto start = std::chrono::steady_clock::now();
        encryptWithCTR(f, key);
        auto end = std::chrono::steady_clock::now();

        long long ns = std::chrono::duration_cast<std::chrono::nanoseconds>(end - start).count();
        std::cout << "Time: " << ns << "ns\n";
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return -1;
    }
    return 0;
}

Key generateKey(int bits) {
    if (bits != 128 && bits != 192 && bits != 256)
        throw std::invalid_argument("Invalid AES key size");

    Key key(bits / 8);
    if (RAND_bytes(key.data(), static_cast<int>(key.size())) != 1)
        throw std::runtime_error("RAND_bytes failed");

    return key;
}