package io.fgobond.planner;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.webkit.WebView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import javax.net.ssl.HttpsURLConnection;

final class AppUpdater {
    static final int ALLOW_INSTALL = 22;
    private static final String PROJECT = "Gulzar2000/fgo-bond-planner";
    private static final String LATEST = "https://api.github.com/repos/" + PROJECT + "/releases/latest";
    private static final String APK = "fgo-bond-planner.apk";
    private static final int MAX_APK_BYTES = 100 * 1024 * 1024;

    private final Activity activity;
    private final WebView web;
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private boolean checked;
    private boolean busy;
    private boolean ready;
    private boolean closed;
    private Release available;

    AppUpdater(Activity activity, WebView web) {
        this.activity = activity;
        this.web = web;
    }

    void check(boolean manual) {
        if (closed || busy || (!manual && checked)) return;
        checked = true;
        busy = true;
        show("checking", "正在检查程序更新…");
        worker.execute(() -> {
            try {
                PackageInfo installed = activity.getPackageManager().getPackageInfo(activity.getPackageName(), 0);
                Release release = latest(installed.versionName);
                finish(() -> {
                    available = release;
                    if (release == null) show("idle", manual ? "当前已是最新版本（" + installed.versionName + "）。" : "");
                    else show("available", "发现新版 " + release.version);
                });
            } catch (Exception error) {
                finish(() -> show("idle", manual ? "无法检查更新，请确认网络可访问 GitHub 后重试。" : ""));
            }
        });
    }

    void open() {
        if (closed || busy) return;
        if (ready) {
            install();
        } else if (available != null) {
            Release release = available;
            new AlertDialog.Builder(activity)
                    .setTitle("程序更新 " + release.version)
                    .setMessage(release.notes.isEmpty() ? "下载后由 Android 确认覆盖安装。" : release.notes)
                    .setNeutralButton("GitHub 下载", (dialog, item) -> openGitHubDownload())
                    .setNegativeButton("取消", null)
                    .setPositiveButton("下载并安装", (dialog, item) -> download(release))
                    .show();
        } else {
            check(true);
        }
    }

    void openGitHubDownload() {
        if (closed || available == null) return;
        try {
            activity.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(available.url)));
        } catch (android.content.ActivityNotFoundException | SecurityException error) {
            android.widget.Toast.makeText(activity, "无法打开链接，请使用应用内下载。", android.widget.Toast.LENGTH_LONG).show();
        }
    }

    private void download(Release release) {
        if (closed || busy) return;
        busy = true;
        show("downloading", "正在下载并校验 " + release.version + "…");
        worker.execute(() -> {
            File temporary = null;
            try {
                temporary = File.createTempFile("planner-", ".apk", activity.getCacheDir());
                downloadApk(release, temporary);
                verifyApk(temporary, release.version);
                if (!temporary.renameTo(UpdateApkProvider.file(activity))) throw new IOException("Could not stage APK");
                finish(() -> {
                    ready = true;
                    show("ready", "已下载 " + release.version);
                    if (activity.hasWindowFocus()) install();
                });
            } catch (Exception error) {
                finish(() -> show("available", "下载或校验失败，请重试。"));
            } finally {
                if (temporary != null) temporary.delete();
            }
        });
    }

    private void install() {
        if (!UpdateApkProvider.file(activity).isFile()) {
            ready = false;
            show("available", "下载文件已被清理，请重新下载。");
            return;
        }
        try {
            if (!activity.getPackageManager().canRequestPackageInstalls()) {
                activity.startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + activity.getPackageName())), ALLOW_INSTALL);
                return;
            }
            Intent install = new Intent(Intent.ACTION_VIEW);
            install.setDataAndType(UpdateApkProvider.uri(activity), UpdateApkProvider.MIME);
            install.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            activity.startActivity(install);
        } catch (android.content.ActivityNotFoundException | SecurityException error) {
            show("ready", "无法打开系统安装界面，请检查设备的安装设置。");
        }
    }

    void returnedFromSettings() {
        if (!ready) return;
        if (activity.getPackageManager().canRequestPackageInstalls()) install();
        else show("ready", "允许此应用安装未知来源应用后即可继续。");
    }

    private void finish(Runnable action) {
        activity.runOnUiThread(() -> {
            if (closed) return;
            busy = false;
            action.run();
        });
    }

    private void show(String state, String message) {
        web.evaluateJavascript("window.showPlannerUpdate?.(" + JSONObject.quote(state) + ","
                + JSONObject.quote(message) + ")", null);
    }

    void close() {
        closed = true;
        worker.shutdownNow();
    }

    private static Release latest(String installed) throws Exception {
        HttpsURLConnection connection = connect(LATEST, "application/vnd.github+json");
        JSONObject json;
        try (InputStream stream = connection.getInputStream(); ByteArrayOutputStream body = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[8192];
            int count;
            while ((count = stream.read(buffer)) != -1) {
                if (body.size() + count > 2 * 1024 * 1024) throw new IOException("Release response too large");
                body.write(buffer, 0, count);
            }
            json = new JSONObject(new String(body.toByteArray(), StandardCharsets.UTF_8));
        } finally {
            connection.disconnect();
        }
        String tag = json.getString("tag_name");
        if (!tag.matches("v[0-9]{1,9}\\.[0-9]{1,9}\\.[0-9]{1,9}")) throw new IOException("Invalid release tag");
        String version = tag.substring(1);
        if (compareVersions(version, installed) <= 0) return null;
        String url = "https://github.com/" + PROJECT + "/releases/download/" + tag + "/" + APK;
        JSONArray assets = json.getJSONArray("assets");
        for (int i = 0; i < assets.length(); i++) {
            JSONObject asset = assets.getJSONObject(i);
            if (!APK.equals(asset.optString("name")) || !url.equals(asset.optString("browser_download_url"))) continue;
            String digest = asset.optString("digest");
            long size = asset.optLong("size");
            if (!digest.matches("sha256:[a-f0-9]{64}") || size <= 0 || size > MAX_APK_BYTES) break;
            String notes = json.optString("body", "").trim();
            return new Release(version, url, digest.substring(7), size, notes.substring(0, Math.min(4000, notes.length())));
        }
        throw new IOException("Release has no verifiable APK");
    }

    private static int compareVersions(String first, String second) {
        String[] left = first.split("\\.");
        String[] right = second.split("\\.");
        for (int i = 0; i < 3; i++) {
            int comparison = Integer.compare(Integer.parseInt(left[i]), Integer.parseInt(right[i]));
            if (comparison != 0) return comparison;
        }
        return 0;
    }

    private static HttpsURLConnection connect(String url, String accept) throws IOException {
        HttpsURLConnection connection = (HttpsURLConnection) new URL(url).openConnection();
        connection.setConnectTimeout(8000);
        connection.setReadTimeout(15000);
        connection.setRequestProperty("Accept", accept);
        connection.setRequestProperty("User-Agent", "FGO-Bond-Planner");
        return connection;
    }

    private static void downloadApk(Release release, File target) throws Exception {
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        HttpsURLConnection connection = connect(release.url, "application/octet-stream");
        try (InputStream input = connection.getInputStream(); FileOutputStream output = new FileOutputStream(target)) {
            byte[] buffer = new byte[32768];
            long total = 0;
            int count;
            while ((count = input.read(buffer)) != -1) {
                total += count;
                if (total > release.size) throw new IOException("APK is larger than expected");
                digest.update(buffer, 0, count);
                output.write(buffer, 0, count);
            }
            StringBuilder hash = new StringBuilder();
            for (byte value : digest.digest()) hash.append(Character.forDigit((value & 255) >> 4, 16))
                    .append(Character.forDigit(value & 15, 16));
            if (total != release.size || !release.sha256.contentEquals(hash)) throw new IOException("APK hash mismatch");
        } finally {
            connection.disconnect();
        }
    }

    @SuppressWarnings("deprecation")
    private void verifyApk(File apk, String version) throws Exception {
        PackageManager manager = activity.getPackageManager();
        int flags = Build.VERSION.SDK_INT >= 28 ? PackageManager.GET_SIGNING_CERTIFICATES : PackageManager.GET_SIGNATURES;
        PackageInfo installed = manager.getPackageInfo(activity.getPackageName(), flags);
        PackageInfo update = manager.getPackageArchiveInfo(apk.getAbsolutePath(), flags);
        if (update == null || !installed.packageName.equals(update.packageName) || !version.equals(update.versionName)
                || versionCode(update) <= versionCode(installed)) throw new IOException("APK identity or version mismatch");
        Signature[] expected = signatures(installed);
        Signature[] received = signatures(update);
        if (expected == null || expected.length == 0 || !Arrays.equals(expected, received)) {
            throw new IOException("APK signer mismatch");
        }
    }

    @SuppressWarnings("deprecation")
    private static long versionCode(PackageInfo info) {
        return Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
    }

    @SuppressWarnings("deprecation")
    private static Signature[] signatures(PackageInfo info) {
        if (Build.VERSION.SDK_INT < 28) return info.signatures;
        return info.signingInfo == null ? null : info.signingInfo.getApkContentsSigners();
    }

    private static final class Release {
        final String version;
        final String url;
        final String sha256;
        final long size;
        final String notes;

        Release(String version, String url, String sha256, long size, String notes) {
            this.version = version;
            this.url = url;
            this.sha256 = sha256;
            this.size = size;
            this.notes = notes;
        }
    }
}
