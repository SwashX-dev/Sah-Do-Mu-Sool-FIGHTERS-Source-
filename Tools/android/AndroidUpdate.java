package com.swashx.fighters;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import java.io.File;
import java.util.Arrays;

/** Called by Godot through JavaClassWrapper. Never grants install privileges. */
public final class AndroidUpdate {
    private AndroidUpdate() {}

    public static int installed(Activity activity) throws Exception {
        return activity.getPackageManager().getPackageInfo(activity.getPackageName(), 0).versionCode;
    }

    public static String open(Activity activity, String path, int expected) {
        try {
            String id = activity.getPackageName();
            PackageManager pm = activity.getPackageManager();
            File file = new File(activity.getFilesDir(), "updates/verified.apk");
            if (!file.getCanonicalPath().equals(new File(path).getCanonicalPath()) || !file.isFile())
                return "Download the update again.";
            // GET_SIGNATURES also works on API 24 and 25. Android independently
            // verifies the signing certificate again at install time.
            PackageInfo current = pm.getPackageInfo(id, PackageManager.GET_SIGNATURES);
            PackageInfo next = pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNATURES);
            if (next == null || !id.equals(next.packageName) || next.versionCode != expected
                    || expected <= current.versionCode || next.signatures == null
                    || !Arrays.equals(current.signatures, next.signatures))
                return "The package, build number or signature does not match.";
            if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) {
                activity.startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + id)));
                return "permission";
            }
            Uri apk = new Uri.Builder().scheme("content").authority(id + ".fileprovider")
                    .path("/filesRoot/updates/verified.apk").build();
            Intent install = new Intent(Intent.ACTION_VIEW)
                    .setDataAndType(apk, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            activity.startActivity(install);
            return "";
        } catch (Exception error) {
            return "Android could not open the installer. Try the official download in your browser.";
        }
    }
}
