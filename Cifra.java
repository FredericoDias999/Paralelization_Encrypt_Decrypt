import java.io.File;
import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.Key;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

public class Cifra {
    private static final String ALGORITHM = "AES/CTR/NoPadding";
    private static final int BLOCK = 16;
    private static final int BUF_SIZE = 1 << 20;

    public void main(String[] args) {
        try {
            Key key = generateKey(128);
            Files.write(Path.of("key_java.bin"), key.getEncoded());
            File f = new File("1.pdf"); //File To Test it With
            /*
                WARM-UP do algoritmo
             */
            for (int i = 0; i < 71; i++) encryptWithCTR(f, key, generateIv());

            long nanoTime = System.nanoTime();
            encryptWithCTR(f, key, generateIv());
            long end = (long) System.nanoTime() - nanoTime;
            System.out.println("Time: " + end/1e6 + "ms");

        } catch (Exception e) {
            System.err.println(e);
            System.exit(-1);
        }
    }

    //Início de paralelização de ficheiro
    /*
            Cada thread poderá tratar de um bloco de encriptação
            Cada um terá que ter o seu próprio iv
            Com nº counter, ordenar para ficheiro ficar igual / guardar nº counter para decifra e
        cifrá-lo e ter ficheiro guardado de qq maneira.
            Ficheiro é dividido, previamente, entre blocos todos e o que restar fazer num novo bloco
        (possível necessitar de padding no algoritmo). --> Cada bloco feito de forma paralela.
     */
    private void encryptWithCTR(File f, Key k, byte [] iv) throws Exception{
        int nCores = Runtime.getRuntime().availableProcessors();
        long totalBlocks = (f.length() + BLOCK - 1) / BLOCK;
        long baseBlocks = totalBlocks / nCores;
        long extra = totalBlocks % nCores;

        Thread [] threads = new Thread[nCores];
        Throwable [] errors = new Throwable[nCores];

        File output = new File(f.getName() + "_java.enc");

        try(
            FileChannel in = FileChannel.open(f.toPath(), StandardOpenOption.READ);
            FileChannel out = FileChannel.open(output.toPath() , StandardOpenOption.CREATE, StandardOpenOption.WRITE, StandardOpenOption.TRUNCATE_EXISTING);
        ) {
            out.write(ByteBuffer.wrap(iv), 0);

            long start = 0;
            for (int i = 0; i < nCores; i++) {

                long nBlocks = baseBlocks + (i < extra ? 1 : 0);
                final long firstBlock = start;
                final long startBlock = start * BLOCK;
                final long end = Math.min(f.length(), (start + nBlocks) * BLOCK);
                final int id = i;
                start += nBlocks;

                threads[i] = new Thread(() -> {
                    try {
                        encryptRange(in, out, k, iv, firstBlock, startBlock, end);
                    } catch (Exception e) {
                        errors[id] = e;
                    }
                });
                threads[i].start();
            }
            for (Thread th : threads) th.join();
        } for (Throwable e : errors) {
            if (e != null) throw new RuntimeException(e);
        }
        
    }
    private void encryptRange(FileChannel in, FileChannel out, Key k, byte[] iv, long firstBlock, long start, long end) throws Exception{
        if (start >= end) return;

        Cipher c = Cipher.getInstance(ALGORITHM);
        c.init(Cipher.ENCRYPT_MODE, new SecretKeySpec(k.getEncoded(), "AES"), new IvParameterSpec(ivPlusBlocks(iv, firstBlock)));

        ByteBuffer buf = ByteBuffer.allocate(BUF_SIZE);
        long pos = start;
        while (pos < end) {
            buf.clear();
            buf.limit((int) Math.min(BUF_SIZE, end - pos));
            int n = in.read(buf, pos);
            if (n < 0) break;

            byte[] enc = c.update(buf.array(), 0, n);
            ByteBuffer ob = ByteBuffer.wrap(enc);
            long wp = pos + BLOCK;
            while (ob.hasRemaining()) wp += out.write(ob, wp);
            pos += n;
        }
    }

    private static byte[] ivPlusBlocks(byte[] iv, long numBlocks) {
        BigInteger v = new BigInteger(1, iv)
                .add(BigInteger.valueOf(numBlocks))
                .mod(BigInteger.ONE.shiftLeft(128));
        byte[] r = v.toByteArray();
        byte[] out = new byte[BLOCK];
        int len = Math.min(r.length, BLOCK);
        System.arraycopy(r, r.length - len, out, BLOCK - len, len);
        return out;
    }

    private static SecretKey generateKey(int n) throws NoSuchAlgorithmException {
        KeyGenerator keyGenerator = KeyGenerator.getInstance("AES");
        keyGenerator.init(n);
        SecretKey key = keyGenerator.generateKey();
        return key;
    }

    private static byte[] generateIv() {
        byte[] iv = new byte[BLOCK];
        new SecureRandom().nextBytes(iv);
        return iv;
    }

}
