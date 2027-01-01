// Copyright (C) 2026 palsoftware
// SPDX-License-Identifier: GPL-3.0-only
// With an additional term about the attribution: see NOTICE

package it.palsoftware.paranza;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.Process;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.spec.ECGenParameterSpec;

/**
 * How a Mac and this phone get to trust each other. Paranza asks it with adb, which the user has already allowed:
 * the Mac learns the certificate of this phone, and gets a secret of its own. The phone keeps only its hash.
 */
public class Pairing extends ContentProvider {
    static final String KEYS = "AndroidKeyStore"; // the private key never leaves it
    private static final String ALIAS = "link";
    /** Link tells it to the Mac, and here only adb can read it: the same one on both sides is the same phone. New at each start. */
    static final String PROOF = random(16);

    /** Readable before the first unlock: there is no secret in it */
    static SharedPreferences store(Context context) {
        return context.createDeviceProtectedStorageContext().getSharedPreferences("link", Context.MODE_PRIVATE);
    }

    static boolean exists(Context context) {
        for (String key : store(context).getAll().keySet()) if (key.startsWith("mac.")) return true;
        return false;
    }

    /** All the Macs. One which adb still accepts pairs again when it connects. */
    static void forget(Context context) {
        SharedPreferences.Editor edit = store(context).edit();
        for (String key : store(context).getAll().keySet()) if (key.startsWith("mac.")) edit.remove(key);
        edit.apply();
    }

    static String id(Context context) { return store(context).getString("id", ""); }

    static boolean accepts(Context context, String mac, String secret) {
        String hash = store(context).getString("mac." + mac, null);
        return hash != null && MessageDigest.isEqual(hash.getBytes(StandardCharsets.UTF_8),
            hash(secret.getBytes(StandardCharsets.UTF_8)).getBytes(StandardCharsets.UTF_8));
    }

    @Override public Bundle call(String method, String mac, Bundle extras) {
        int caller = Binder.getCallingUid();
        if (caller != Process.SHELL_UID && caller != Process.ROOT_UID) throw new SecurityException("only adb");
        if ("proof".equals(method)) {
            Bundle answer = new Bundle();
            answer.putString("proof", PROOF);
            return answer;
        }
        if (!"pair".equals(method) || mac == null || !mac.matches("[0-9A-Fa-f-]{36}")) throw new IllegalArgumentException();
        try {
            Context context = getContext();
            String certificate = certificate(); // before saving: Boot starts the link as soon as a Mac is there
            String secret = random(32);
            SharedPreferences store = store(context);
            SharedPreferences.Editor edit = store.edit().putString("mac." + mac, hash(secret.getBytes(StandardCharsets.UTF_8)));
            if (id(context).isEmpty()) edit.putString("id", random(8));
            if (!edit.commit()) throw new IllegalStateException("not saved");
            Bundle answer = new Bundle();
            answer.putString("id", id(context));
            answer.putString("certificate", certificate);
            answer.putString("secret", secret);
            return answer;
        } catch (GeneralSecurityException | java.io.IOException e) {
            throw new IllegalStateException(e);
        }
    }

    private static synchronized String certificate() throws GeneralSecurityException, java.io.IOException {
        KeyStore keys = KeyStore.getInstance(KEYS);
        keys.load(null);
        if (!keys.containsAlias(ALIAS)) {
            KeyPairGenerator generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, KEYS);
            generator.initialize(new KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(new ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256) // TLS makes the digest by itself
                .build());
            generator.generateKeyPair();
        }
        return hash(keys.getCertificate(ALIAS).getEncoded());
    }

    private static String random(int length) {
        byte[] bytes = new byte[length];
        new SecureRandom().nextBytes(bytes);
        return hex(bytes);
    }

    private static String hash(byte[] bytes) {
        try {
            return hex(MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
    }

    private static String hex(byte[] bytes) {
        StringBuilder text = new StringBuilder();
        for (byte b : bytes) text.append(String.format("%02x", b));
        return text.toString();
    }

    @Override public boolean onCreate() { return true; }
    @Override public Cursor query(Uri uri, String[] columns, String where, String[] values, String order) { return null; }
    @Override public String getType(Uri uri) { return null; }
    @Override public Uri insert(Uri uri, ContentValues values) { return null; }
    @Override public int delete(Uri uri, String where, String[] values) { return 0; }
    @Override public int update(Uri uri, ContentValues values, String where, String[] arguments) { return 0; }
}
