import java.io.File;
import java.security.InvalidAlgorithmParameterException;
import java.security.InvalidKeyException;
import java.security.Key;
import java.security.NoSuchAlgorithmException;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.NoSuchPaddingException;
import javax.crypto.SecretKey;
import javax.crypto.spec.IvParameterSpec;

public class Cifra {
    private static final String ALGORITHM = "AES/CTR/NoPadding";

    public void main(String[] args) {
        try {
            Key key = generateKey(128);
            File f = new File("");
            /*
                WARM-UP do algoritmo
             */
            long nanoTime = System.nanoTime();
            encryptWithCTR(f, key);
            long end = (long) System.nanoTime() - nanoTime;
            System.out.println("Time: " + end + "ns");

        } catch (NoSuchAlgorithmException e) {
            System.err.println(e);
            System.exit(-1);
        }
    }

    private void encryptWithCTR(File f, Key k) {
        byte [] iv = new byte[16];
        IvParameterSpec ivParams = new IvParameterSpec(iv);
        try {
            Cipher c = Cipher.getInstance(ALGORITHM);
            c.init(Cipher.ENCRYPT_MODE, k, ivParams);
            //Início de paralelização de ficheiro
            /*
                    Cada thread poderá tratar de um bloco de encriptação
                    Cada um terá que ter o seu próprio iv
                    Com nº counter, ordenar para ficheiro ficar igual / guardar nº counter para decifra e
                cifrá-lo e ter ficheiro guardado de qq maneira.
                    Ficheiro é dividido, previamente, entre blocos todos e o que restar fazer num novo bloco
                (possível necessitar de padding no algoritmo). --> Cada bloco feito de forma paralela.
             */
        } catch (InvalidAlgorithmParameterException | InvalidKeyException | NoSuchAlgorithmException | NoSuchPaddingException e) {
            System.err.println(e);
            System.exit(-1);
        }
        
    }
    private static SecretKey generateKey(int n) throws NoSuchAlgorithmException {
        KeyGenerator keyGenerator = KeyGenerator.getInstance("AES");
        keyGenerator.init(n);
        SecretKey key = keyGenerator.generateKey();
        return key;
    }

}
