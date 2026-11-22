package dev.lakeport.harbor.account;

import android.app.Activity;
import android.app.Instrumentation;
import android.os.Bundle;
import android.content.Context;
import java.security.SecureRandom;
import java.util.Arrays;

/** Executes the production secure store under the real Harbor Chat UID/AndroidKeyStore. */
public final class HarborSecureInstrumentation extends Instrumentation {
    private String phase;
    @Override public void onCreate(Bundle args) { phase = args.getString("phase", "write"); start(); }
    private static void check(boolean value) { if (!value) throw new AssertionError("secure-store invariant"); }
    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Context context = getTargetContext();
            HarborSecureStore store = new HarborSecureStore(context);
            String account = "https://secure-acceptance.invalid";
            if ("write".equals(phase)) {
                store.remove(account); check(store.read(account) == null);
                byte[] secret = new byte[32]; new SecureRandom().nextBytes(secret);
                store.put(account, secret); check(Arrays.equals(secret, store.read(account)));
                boolean bad = false;
                try { store.put("", secret); } catch (Exception expected) { bad = true; }
                check(bad);
                bad = false; try { store.put(account, new byte[0]); } catch (Exception expected) { bad = true; }
                check(bad);
                Arrays.fill(secret, (byte) 0);
            } else {
                check(store.read(account) != null && store.read(account).length == 32);
                byte[] replacement = new byte[48]; new SecureRandom().nextBytes(replacement);
                store.put(account, replacement); check(Arrays.equals(replacement, store.read(account)));
                String identity = android.util.Base64.encodeToString(java.security.MessageDigest.getInstance("SHA-256")
                        .digest(account.getBytes(java.nio.charset.StandardCharsets.UTF_8)), android.util.Base64.NO_WRAP);
                android.content.SharedPreferences prefs = context.getSharedPreferences("harbor-credentials-v1", Context.MODE_PRIVATE);
                String record = prefs.getString(identity, "");
                String[] parts = record.split(":", -1);
                byte[] corrupted = android.util.Base64.decode(parts[1], android.util.Base64.NO_WRAP);
                corrupted[0] ^= 1;
                check(prefs.edit().putString(identity, parts[0] + ":" + android.util.Base64.encodeToString(corrupted, android.util.Base64.NO_WRAP)).commit());
                boolean tagRejected = false;
                try { store.read(account); } catch (java.security.GeneralSecurityException expected) { tagRejected = true; }
                check(tagRejected);
                check(prefs.edit().putString(identity, "damaged-record").commit());
                boolean rejected = false;
                try { store.read(account); } catch (java.security.GeneralSecurityException expected) { rejected = true; }
                check(rejected);
                store.remove(account); store.remove(account); check(store.read(account) == null);
                Arrays.fill(replacement, (byte) 0);
            }
            result.putString("result", "PASS " + phase + " production AndroidKeyStore; secrets redacted");
            finish(Activity.RESULT_OK, result);
        } catch (Throwable failure) {
            result.putString("result", "FAILED " + phase + " " + failure.getClass().getSimpleName());
            finish(Activity.RESULT_CANCELED, result);
        }
    }
}
