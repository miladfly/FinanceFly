package com.miladfly.financefly;

import android.app.Activity;
import android.app.KeyguardManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.hardware.fingerprint.FingerprintManager;
import android.os.Build;
import android.os.CancellationSignal;
import android.os.SystemClock;

/** Fingerprint / face app lock. The phone's own PIN or pattern always works too, so nobody gets locked out. */
final class Lock {
    static final int REQ_CREDENTIAL = 41;
    private static final long RELOCK_AFTER = 30_000;              // away longer than this: lock again
    private static final long SYSTEM_SCREEN_GRACE = 5 * 60_000;   // while picking a file, sharing or printing

    interface Result {
        void done(boolean ok);
    }

    private final Activity activity;
    private final SharedPreferences prefs;
    private Result pending;
    private boolean viaCredentialScreen;
    private boolean systemScreen;
    private long backgroundAt;
    private long unlockedAt = -1;

    Lock(Activity activity, SharedPreferences prefs) {
        this.activity = activity;
        this.prefs = prefs;
    }

    boolean enabled() {
        return prefs.getBoolean("lock", false);
    }

    void setEnabled(boolean on) {
        prefs.edit().putBoolean("lock", on).apply();
    }

    boolean busy() {
        return pending != null;
    }

    boolean biometricsAvailable() {
        if (Build.VERSION.SDK_INT >= 29) {
            BiometricManager m = activity.getSystemService(BiometricManager.class);
            if (m == null) return false;
            int status = Build.VERSION.SDK_INT >= 30
                    ? m.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
                    : m.canAuthenticate();
            return status == BiometricManager.BIOMETRIC_SUCCESS;
        }
        FingerprintManager f = activity.getSystemService(FingerprintManager.class);
        return f != null && f.isHardwareDetected() && f.hasEnrolledFingerprints();
    }

    String name() {
        PackageManager pm = activity.getPackageManager();
        if (pm.hasSystemFeature(PackageManager.FEATURE_FINGERPRINT)) return "اثر انگشت";
        if (Build.VERSION.SDK_INT >= 29 && pm.hasSystemFeature(PackageManager.FEATURE_FACE)) return "تشخیص چهره";
        return "رمز گوشی";
    }

    /** Asks for fingerprint / face or the phone PIN. While one request is showing, another one fails at once. */
    void authenticate(String reason, Result result) {
        if (pending != null) {
            result.done(false);
            return;
        }
        KeyguardManager kg = keyguard();
        if (kg == null || !kg.isDeviceSecure()) { // no PIN on the phone: nothing to check against
            unlockedNow();
            result.done(true);
            return;
        }
        pending = result;
        viaCredentialScreen = false;
        // Android 9's BiometricPrompt crashes on phones without a fingerprint sensor, so use it there only
        // when a fingerprint is set up; otherwise (and before Android 9) show the PIN / pattern screen.
        if (Build.VERSION.SDK_INT >= 29 || (Build.VERSION.SDK_INT == 28 && biometricsAvailable())) prompt(reason);
        else credentialScreen(reason);
    }

    private KeyguardManager keyguard() {
        return (KeyguardManager) activity.getSystemService(Context.KEYGUARD_SERVICE);
    }

    private void prompt(final String reason) {
        BiometricPrompt.Builder b = new BiometricPrompt.Builder(activity).setTitle("FinanceFly").setSubtitle(reason);
        if (Build.VERSION.SDK_INT >= 30) {
            b.setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_WEAK
                    | BiometricManager.Authenticators.DEVICE_CREDENTIAL);
        } else if (Build.VERSION.SDK_INT >= 29) {
            b.setDeviceCredentialAllowed(true);
        } else {
            b.setNegativeButton("رمز گوشی", activity.getMainExecutor(), (dialog, which) -> credentialScreen(reason));
        }
        b.build().authenticate(new CancellationSignal(), activity.getMainExecutor(), new BiometricPrompt.AuthenticationCallback() {
            @Override
            public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult r) {
                finish(true);
            }

            @Override
            public void onAuthenticationError(int code, CharSequence message) {
                if (viaCredentialScreen) return;
                // Android 9 offers no PIN inside this dialog: no fingerprint or too many tries -> the PIN screen
                if (Build.VERSION.SDK_INT < 29 && code != BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED
                        && code != BiometricPrompt.BIOMETRIC_ERROR_CANCELED) {
                    credentialScreen(reason);
                } else {
                    finish(false);
                }
            }
        });
    }

    private void credentialScreen(String reason) {
        if (pending == null) return;
        viaCredentialScreen = true;
        Intent i = keyguard().createConfirmDeviceCredentialIntent("FinanceFly", reason);
        if (i == null) finish(true);
        else activity.startActivityForResult(i, REQ_CREDENTIAL);
    }

    void credentialResult(int resultCode) {
        finish(resultCode == Activity.RESULT_OK);
    }

    private void finish(boolean ok) {
        Result r = pending;
        pending = null;
        viaCredentialScreen = false;
        if (ok) unlockedNow();
        if (r != null) r.done(ok);
    }

    private void unlockedNow() {
        unlockedAt = SystemClock.elapsedRealtime();
    }

    /** True right after a successful unlock, so the saved login doesn't ask a second time. */
    boolean justUnlocked() {
        return unlockedAt >= 0 && SystemClock.elapsedRealtime() - unlockedAt < 15_000;
    }

    /** Call before opening the file picker, share or print screen: those count as being away. */
    void expectSystemScreen() {
        systemScreen = true;
    }

    void stopped() {
        if (pending == null) backgroundAt = SystemClock.elapsedRealtime();
    }

    void resumed() {
        systemScreen = false;
    }

    /** Called when the app comes back to the screen. */
    boolean shouldRelock() {
        long since = backgroundAt;
        backgroundAt = 0;
        long grace = systemScreen ? SYSTEM_SCREEN_GRACE : RELOCK_AFTER;
        boolean relock = enabled() && since != 0 && SystemClock.elapsedRealtime() - since > grace;
        if (relock) unlockedAt = -1;
        return relock;
    }
}
