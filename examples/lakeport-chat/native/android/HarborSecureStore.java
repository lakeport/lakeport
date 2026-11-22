package dev.lakeport.harbor.account;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.GeneralSecurityException;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** AndroidKeyStore-backed, AES-GCM sealed device-local credentials. No plaintext fallback. */
public final class HarborSecureStore {
    private static final String ALIAS = "dev.lakeport.harbor.credentials.v1";
    private final SharedPreferences storage;
    public HarborSecureStore(Context context) {
        // Ciphertext must not be backed up independently of the device-bound key.
        storage = context.getSharedPreferences("harbor-credentials-v1", Context.MODE_PRIVATE);
    }
    private static String key(String account) throws GeneralSecurityException {
        if (account == null || account.isEmpty() || account.length() > 512 || account.indexOf('\0') >= 0)
            throw new GeneralSecurityException("Invalid credential identity");
        try {
            return Base64.encodeToString(java.security.MessageDigest.getInstance("SHA-256")
                    .digest(account.getBytes(StandardCharsets.UTF_8)), Base64.NO_WRAP);
        } catch (GeneralSecurityException error) { throw new GeneralSecurityException("Credential identity unavailable"); }
    }
    private static synchronized SecretKey secretKey(boolean create) throws GeneralSecurityException {
        try {
            KeyStore ks = KeyStore.getInstance("AndroidKeyStore"); ks.load(null);
            if (ks.containsAlias(ALIAS)) return (SecretKey) ks.getKey(ALIAS, null);
            if (!create) throw new GeneralSecurityException("Device credential key unavailable");
            KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
            generator.init(new KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setRandomizedEncryptionRequired(true).setKeySize(256).build());
            return generator.generateKey();
        } catch (Exception error) { throw new GeneralSecurityException("Device credential key unavailable"); }
    }
    public synchronized void put(String account, byte[] value) throws GeneralSecurityException {
        if (value == null || value.length == 0 || value.length > 16384) throw new GeneralSecurityException("Invalid credential size");
        String identity = key(account);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding"); cipher.init(Cipher.ENCRYPT_MODE, secretKey(true));
        cipher.updateAAD(account.getBytes(StandardCharsets.UTF_8));
        byte[] sealed = cipher.doFinal(value);
        String record = Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP) + ":" + Base64.encodeToString(sealed, Base64.NO_WRAP);
        if (!storage.edit().putString(identity, record).commit()) throw new GeneralSecurityException("Credential persistence failed");
    }
    public synchronized byte[] read(String account) throws GeneralSecurityException {
        String record = storage.getString(key(account), null);
        if (record == null) return null;
        try {
            String[] parts = record.split(":", -1);
            if (parts.length != 2) throw new GeneralSecurityException("Invalid credential record");
            byte[] iv = Base64.decode(parts[0], Base64.NO_WRAP);
            if (iv.length != 12) throw new GeneralSecurityException("Invalid credential nonce");
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, secretKey(false), new GCMParameterSpec(128, iv));
            cipher.updateAAD(account.getBytes(StandardCharsets.UTF_8));
            return cipher.doFinal(Base64.decode(parts[1], Base64.NO_WRAP));
        } catch (Exception error) { throw new GeneralSecurityException("Credential is unavailable or damaged"); }
    }
    public synchronized void remove(String account) throws GeneralSecurityException {
        if (!storage.edit().remove(key(account)).commit()) throw new GeneralSecurityException("Credential deletion failed");
    }
}
