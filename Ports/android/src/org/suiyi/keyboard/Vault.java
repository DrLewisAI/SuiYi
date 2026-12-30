package org.suiyi.keyboard;

import android.content.*;
import android.security.keystore.*;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;

// Ciphertext stays in the app's private storage and is excluded from backups.
final class Vault {
    private static final String ALIAS="org.suiyi.keyboard.providers.v1";
    private final SharedPreferences store;
    Vault(Context c){store=c.getSharedPreferences("providers",Context.MODE_PRIVATE);}
    boolean helium(){return store.getBoolean("google",false);}
    private static String entry(boolean helium){return helium?"g":"d";}
    boolean has(boolean helium){return store.contains(entry(helium));}
    void remove(boolean helium){store.edit().remove(entry(helium)).apply();}
    private static SecretKey key(boolean create) throws Exception {
        KeyStore keys=KeyStore.getInstance("AndroidKeyStore");
        keys.load(null);
        if(keys.containsAlias(ALIAS))return (SecretKey)keys.getKey(ALIAS,null);
        if(!create)throw new IllegalStateException();
        KeyGenerator gen=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return gen.generateKey();
    }
    void save(boolean helium,String value) throws Exception {
        SharedPreferences.Editor edit=store.edit().putBoolean("google",helium);
        if(!value.isEmpty()){
            if(!value.matches("[A-Za-z0-9._-]{16,512}"))throw new IllegalArgumentException();
            if(helium==value.startsWith("sk-"))throw new IllegalArgumentException();
            Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE,key(true));
            cipher.updateAAD(entry(helium).getBytes(StandardCharsets.UTF_8));
            String iv=Base64.encodeToString(cipher.getIV(),Base64.NO_WRAP);
            String bytes=Base64.encodeToString(cipher.doFinal(value.getBytes(StandardCharsets.UTF_8)),Base64.NO_WRAP);
            edit.putString(entry(helium),iv+"."+bytes);
        }else if(!has(helium))throw new IllegalArgumentException();
        if(!edit.commit())throw new IllegalStateException();
    }
    String load(boolean helium) throws Exception {
        String[] parts=store.getString(entry(helium),"").split("\\.");
        if(parts.length!=2)throw new IllegalStateException();
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE,key(false),new GCMParameterSpec(128,Base64.decode(parts[0],Base64.NO_WRAP)));
        cipher.updateAAD(entry(helium).getBytes(StandardCharsets.UTF_8));
        return new String(cipher.doFinal(Base64.decode(parts[1],Base64.NO_WRAP)),StandardCharsets.UTF_8);
    }
}
