#include <openssl/evp.h>
#include <openssl/rand.h>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <exception>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

static const int    BLOCK    = 16;
static const size_t BUF_SIZE = 1 << 20;

using Bytes = std::vector<unsigned char>;

static Bytes ivPlusBlocks(const Bytes& iv, uint64_t numBlocks) {
    Bytes out(iv);
    unsigned carry = 0;
    for (int i = BLOCK - 1; i >= 0; --i) {
        unsigned sum = out[i] + (unsigned)(numBlocks & 0xFF) + carry;
        out[i] = (unsigned char)(sum & 0xFF);
        carry = sum >> 8;
        numBlocks >>= 8;
    }
    return out;
}

static Bytes randomBytes(int n) {
    Bytes b(n);
    if (RAND_bytes(b.data(), n) != 1) throw std::runtime_error("RAND_bytes failed");
    return b;
}

static void encryptRange(const std::string& inPath, const std::string& outPath, const Bytes& key, const Bytes& iv, uint64_t firstBlock, uint64_t start, uint64_t end) {
    if (start >= end) return;

    std::ifstream in(inPath, std::ios::binary);
    std::fstream  out(outPath, std::ios::in | std::ios::out | std::ios::binary);
    if (!in || !out) throw std::runtime_error("cannot open input/output file");

    std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)>
        ctx(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    Bytes ctr = ivPlusBlocks(iv, firstBlock);
    if (!ctx || EVP_EncryptInit_ex(ctx.get(), EVP_aes_128_ctr(), nullptr, key.data(), ctr.data()) != 1)
        throw std::runtime_error("cipher init failed");
    
    Bytes inBuf(BUF_SIZE), outBuf(BUF_SIZE + BLOCK);
    uint64_t pos = start;
    in.seekg((std::streamoff)pos);
    out.seekp((std::streamoff)(pos + BLOCK));

    while (pos < end) {
        size_t n = (size_t)std::min<uint64_t>(BUF_SIZE, end - pos);
        in.read(reinterpret_cast<char*>(inBuf.data()), (std::streamsize)n);
        if ((size_t)in.gcount() != n) throw std::runtime_error("read failed");

        int outLen = 0;
        if (EVP_EncryptUpdate(ctx.get(), outBuf.data(), &outLen, inBuf.data(), (int)n) != 1)
            throw std::runtime_error("encrypt failed");
        out.write(reinterpret_cast<char*>(outBuf.data()), outLen);
        pos += n;
    }

    int finLen = 0;
    EVP_EncryptFinal_ex(ctx.get(), outBuf.data(), &finLen);
    out.flush();
    if (!out) throw std::runtime_error("write failed");
}

static void encryptWithCTR(const std::string& inPath, const Bytes& key, const Bytes& iv) {
    unsigned nCores = std::max(1u, std::thread::hardware_concurrency());
    uint64_t size        = std::filesystem::file_size(inPath);
    uint64_t totalBlocks = (size + BLOCK - 1) / BLOCK;
    uint64_t baseBlocks  = totalBlocks / nCores;
    uint64_t extra       = totalBlocks % nCores;

    std::string outPath = std::filesystem::path(inPath).filename().string() + "_c++.enc";

        {
        std::ofstream out(outPath, std::ios::binary | std::ios::trunc);
        if (!out) throw std::runtime_error("cannot create output file");
        out.write(reinterpret_cast<const char*>(iv.data()), BLOCK);
    }

    std::vector<std::thread> threads;
    std::vector<std::exception_ptr> errors(nCores);

    uint64_t startBlock = 0;
    for (unsigned i = 0; i < nCores; i++) {
        uint64_t nBlocks    = baseBlocks + (i < extra ? 1 : 0);
        uint64_t firstBlock = startBlock;
        uint64_t start      = startBlock * BLOCK;
        uint64_t end        = std::min<uint64_t>(size, (startBlock + nBlocks) * BLOCK);
        startBlock += nBlocks;

        threads.emplace_back([&, i, firstBlock, start, end] {
            try {
                encryptRange(inPath, outPath, key, iv, firstBlock, start, end);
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
        Bytes key = randomBytes(16);
        std::ofstream kf("key_c++.bin", std::ios::binary | std::ios::trunc);
        kf.write(reinterpret_cast<const char*>(key.data()), key.size());
        if (!kf) throw std::runtime_error("could not write key.bin");
        kf.close();
        std::string file = "1.pdf";
        auto t0 = std::chrono::steady_clock::now();
        encryptWithCTR(file, key, randomBytes(BLOCK));
        auto t1 = std::chrono::steady_clock::now();
        long long ns = std::chrono::duration_cast<std::chrono::nanoseconds>(t1 - t0).count();
        std::cout << "Time: " << ns / 1e6 << "ms\n";
    } catch (const std::exception& e) {
        std::cerr << e.what() << "\n";
        return 1;
    }
    return 0;
}