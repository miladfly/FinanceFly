package com.miladfly.financefly;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.security.KeyStore;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * The saved username/password per server, encrypted with a key that never leaves the phone's
 * Android Keystore. It is only used after the fingerprint / face / PIN check.
 */
final class LoginStore {
    private static final String ALIAS = "financefly-login";
    private static final String CIPHER = "AES/GCM/NoPadding";

    static final class Login {
        final String username;
        final String password;

        Login(String username, String password) {
            this.username = username;
            this.password = password;
        }
    }

    private final SharedPreferences prefs;

    LoginStore(Context c) {
        prefs = c.getSharedPreferences("logins", Context.MODE_PRIVATE);
    }

    Login load(String server) {
        String saved = prefs.getString(server, null);
        if (saved == null) return null;
        try {
            String[] parts = saved.split(":", 2);
            Cipher cipher = Cipher.getInstance(CIPHER);
            cipher.init(Cipher.DECRYPT_MODE, key(), new GCMParameterSpec(128, Base64.decode(parts[0], Base64.NO_WRAP)));
            byte[] plain = cipher.doFinal(Base64.decode(parts[1], Base64.NO_WRAP));
            JSONObject o = new JSONObject(new String(plain, StandardCharsets.UTF_8));
            return new Login(o.getString("u"), o.getString("p"));
        } catch (Exception e) {
            delete(server); // unreadable (e.g. restored on another phone): ask for the password again
            return null;
        }
    }

    void save(String server, Login login) {
        try {
            Cipher cipher = Cipher.getInstance(CIPHER);
            cipher.init(Cipher.ENCRYPT_MODE, key());
            JSONObject o = new JSONObject().put("u", login.username).put("p", login.password);
            byte[] data = cipher.doFinal(o.toString().getBytes(StandardCharsets.UTF_8));
            prefs.edit().putString(server, Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP)
                    + ":" + Base64.encodeToString(data, Base64.NO_WRAP)).apply();
        } catch (Exception e) {
            delete(server);
        }
    }

    void delete(String server) {
        prefs.edit().remove(server).apply();
    }

    private static SecretKey key() throws Exception {
        KeyStore store = KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        if (store.containsAlias(ALIAS)) return (SecretKey) store.getKey(ALIAS, null);
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build());
        return generator.generateKey();
    }
}
