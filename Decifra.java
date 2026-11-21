import java.io.File;
import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.Key;
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

public class Decifra {

    private static final String ALGORITHM = "AES/CTR/NoPadding";
    private static final int BLOCK = 16;
    private static final int BUF_SIZE = 1 << 20;

    public static void main(String[] args) throws  Exception{
        byte[] raw = Files.readAllBytes(Path.of("key_java.bin"));
        Key key = new SecretKeySpec(raw, "AES");

        File f = new File("1.pdf_java.enc");

        /*
            WARM-UP do algoritmo
        */
        for (int i = 0; i < 70; i++) decryptWithCTR(f, key);

        long nanoTime = System.nanoTime();
        decryptWithCTR(f, key);
        long end = (long) System.nanoTime() - nanoTime;
        System.out.println("Time: " + end/1e6 + "ms");
    }

    private static void decryptWithCTR(File f, Key key) throws Exception{
        int nCores = Runtime.getRuntime().availableProcessors();
        long totalBlocks = (f.length() - 1) / BLOCK;
        long baseBlocks = totalBlocks / nCores;
        long extra = totalBlocks % nCores;

        Thread [] threads = new Thread[nCores];
        Throwable [] errors = new Throwable[nCores];

        File output = new File("1_dec_java.pdf");

        try(
            FileChannel in = FileChannel.open(f.toPath(), StandardOpenOption.READ);
            FileChannel out = FileChannel.open(output.toPath() , StandardOpenOption.CREATE, StandardOpenOption.WRITE, StandardOpenOption.TRUNCATE_EXISTING);
        ) {
            ByteBuffer ivBuf = ByteBuffer.allocate(BLOCK);
            while (ivBuf.hasRemaining()) if (in.read(ivBuf, ivBuf.position()) < 0) break;
            final byte [] iv = ivBuf.array();

            long start = 0;
            for (int i = 0; i < nCores; i++) {
                long nBlocks = baseBlocks + (i < extra ? 1 : 0);
                final long firstBlock = start;
                final long startByte = start * BLOCK;
                final long endByte = Math.min((f.length() - BLOCK), (start + nBlocks) * BLOCK);
                final int id = i;
                start += nBlocks;

                threads[i] = new Thread(() -> {
                    try {
                        decryptRange(in, out, key, iv, firstBlock, startByte, endByte);
                    } catch (Exception e) {
                        errors[id] = e;
                    }
                });
                    threads[i].start();
                }
                for (Thread th : threads) th.join();
        }
        for (Throwable e : errors) {
            if (e != null) throw new RuntimeException(e);
        }
    }

    private static void decryptRange(FileChannel in, FileChannel out, Key key, byte[] iv, long firstBlock, long startByte, long endByte) throws Exception{
        
        if (startByte >= endByte) return;

        Cipher c = Cipher.getInstance(ALGORITHM);
        c.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key.getEncoded(), "AES"),
                new IvParameterSpec(ivPlusBlocks(iv, firstBlock)));

        ByteBuffer buf = ByteBuffer.allocate(BUF_SIZE);
        long pos = startByte;
        while (pos < endByte) {
            buf.clear();
            buf.limit((int) Math.min(BUF_SIZE, endByte - pos));
            int n = in.read(buf, pos + BLOCK);
            if (n < 0) break;

            byte[] dec = c.update(buf.array(), 0, n);
            ByteBuffer ob = ByteBuffer.wrap(dec);
            long wp = pos;
            while (ob.hasRemaining()) wp += out.write(ob, wp);
            pos += n;
        }
    }

    private static byte[] ivPlusBlocks(byte[] iv, long firstBlock) {
        BigInteger v = new BigInteger(1, iv)
                .add(BigInteger.valueOf(firstBlock))
                .mod(BigInteger.ONE.shiftLeft(128));
        byte[] r = v.toByteArray();
        byte[] out = new byte[BLOCK];
        int len = Math.min(r.length, BLOCK);
        System.arraycopy(r, r.length - len, out, BLOCK - len, len);
        return out;
    }
}
