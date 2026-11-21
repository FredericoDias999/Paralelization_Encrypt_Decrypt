#include <openssl/evp.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <exception>
#include <fstream>
#include <iostream>
#include <iterator>
#include <memory>
#include <stdexcept>
#include <thread>
#include <vector>

constexpr uint64_t BLOCK = 16;
constexpr size_t BUF_SIZE = 256 * 1024;
using Iv = std::array<uint8_t, BLOCK>;

struct Fd {
    int fd;
    ~Fd() { if (fd >= 0) close(fd); }
};

// 128-bit big-endian add (wraps mod 2^128, like the BigInteger version)
Iv ivPlusBlocks(const Iv& iv, uint64_t n) {
    Iv r = iv;
    unsigned carry = 0;
    for (int i = BLOCK - 1; i >= 0; i--) {
        unsigned sum = r[i] + (unsigned)(n & 0xFF) + carry;
        r[i] = sum & 0xFF;
        carry = sum >> 8;
        n >>= 8;
    }
    return r;
}

void decryptRange(int in, int out, const std::vector<uint8_t>& key, const Iv& iv,
                  uint64_t firstBlock, uint64_t startByte, uint64_t endByte) {
    if (startByte >= endByte) return;

    Iv ctr = ivPlusBlocks(iv, firstBlock);
    std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)>
        ctx(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    if (!ctx || EVP_DecryptInit_ex(ctx.get(), EVP_aes_128_ctr(), nullptr,
                                   key.data(), ctr.data()) != 1)
        throw std::runtime_error("cipher init failed");

    std::unique_ptr<uint8_t[]> buf(new uint8_t[BUF_SIZE]);
    uint64_t pos = startByte;
    while (pos < endByte) {
        size_t want = std::min<uint64_t>(BUF_SIZE, endByte - pos);
        ssize_t n = pread(in, buf.get(), want, pos + BLOCK);
        if (n < 0) throw std::runtime_error("pread failed");
        if (n == 0) break;

        int outLen = 0;
        if (EVP_DecryptUpdate(ctx.get(), buf.get(), &outLen, buf.get(), (int)n) != 1)
            throw std::runtime_error("decrypt failed");

        uint64_t wp = pos;
        int written = 0;
        while (written < outLen) {
            ssize_t w = pwrite(out, buf.get() + written, outLen - written, wp);
            if (w < 0) throw std::runtime_error("pwrite failed");
            written += (int)w;
            wp += w;
        }
        pos += n;
    }
}

void decryptWithCTR(const char* path, const std::vector<uint8_t>& key) {
    uint64_t nCores = std::max(1u, std::thread::hardware_concurrency());

    Fd in{open(path, O_RDONLY)};
    Fd out{open("1_dec_c++.pdf", O_CREAT | O_WRONLY | O_TRUNC, 0644)};
    if (in.fd < 0 || out.fd < 0) throw std::runtime_error("open failed");

    struct stat st;
    if (fstat(in.fd, &st) != 0) throw std::runtime_error("fstat failed");
    uint64_t len = st.st_size;
    if (ftruncate(out.fd, len - BLOCK) != 0) throw std::runtime_error("ftruncate failed");

    Iv iv;
    if (pread(in.fd, iv.data(), BLOCK, 0) != (ssize_t)BLOCK)
        throw std::runtime_error("could not read IV");

    uint64_t totalBlocks = (len - 1) / BLOCK;
    uint64_t baseBlocks = totalBlocks / nCores;
    uint64_t extra = totalBlocks % nCores;

    std::vector<std::thread> threads;
    std::vector<std::exception_ptr> errors(nCores);

    uint64_t start = 0;
    for (uint64_t i = 0; i < nCores; i++) {
        uint64_t nBlocks = baseBlocks + (i < extra ? 1 : 0);
        uint64_t firstBlock = start;
        uint64_t startByte = start * BLOCK;
        uint64_t endByte = std::min(len - BLOCK, (start + nBlocks) * BLOCK);
        start += nBlocks;

        threads.emplace_back([&, i, firstBlock, startByte, endByte] {
            try {
                decryptRange(in.fd, out.fd, key, iv, firstBlock, startByte, endByte);
            } catch (...) {
                errors[i] = std::current_exception();
            }
        });
    }
    for (auto& t : threads) t.join();
    for (auto& e : errors) if (e) std::rethrow_exception(e);
}

int main() {
    try {
        std::ifstream kf("key_c++.bin", std::ios::binary);
        std::vector<uint8_t> key((std::istreambuf_iterator<char>(kf)), {});

        auto t0 = std::chrono::steady_clock::now();
        decryptWithCTR("1.pdf_java.enc", key);
        auto t1 = std::chrono::steady_clock::now();

        std::cout << "Time: "
                << std::chrono::duration<double, std::milli>(t1 - t0).count() << "ms\n";
    } catch (const std::exception& e) {
        std::cerr << e.what() << "\n";
        return -1;
    }
}