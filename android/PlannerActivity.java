package io.fgobond.planner;

import android.app.Activity;
import android.app.ActivityManager;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.util.Base64;
import android.view.WindowInsets;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;

public final class PlannerActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String HOME = "https://" + HOST + "/assets/index.html";
    private static final int OPEN_CAPTURE = 20;
    private static final int SAVE_EXPORT = 21;
    private WebView web;
    private AppUpdater updater;
    private ValueCallback<Uri[]> pendingFile;
    private byte[] pendingExport;
    private String pendingExportName;

    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(0xff122d39);
        web = new WebView(this);
        root.addView(web, new FrameLayout.LayoutParams(-1, -1));
        setContentView(root);
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((view, insets) -> {
                Insets padding = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.ime() | WindowInsets.Type.displayCutout());
                view.setPadding(padding.left, padding.top, padding.right, padding.bottom);
                return insets;
            });
            root.requestApplyInsets();
        }
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.getSettings().setAllowFileAccess(false);
        web.getSettings().setAllowContentAccess(true);
        updater = new AppUpdater(this, web);
        web.addJavascriptInterface(new ExportBridge(), "AndroidPlanner");
        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return !isAppAsset(request.getUrl()) || !"/assets/index.html".equals(request.getUrl().getPath());
            }

            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri url = request.getUrl();
                if (!isAppAsset(url)) {
                    return "GET".equals(request.getMethod()) && isGameData(url) ? null : missing();
                }
                String path = url.getPath();
                if (path != null && path.matches("/assets/(portraits/(svt|ce)|class-icons/class)-[0-9]+\\.png")) {
                    try {
                        return new WebResourceResponse("image/png", null, getAssets().open(path.substring(8)));
                    } catch (IOException error) {
                        return missing();
                    }
                }
                String asset = url.getLastPathSegment();
                String type;
                switch (asset == null ? "" : asset) {
                    case "index.html": type = "text/html"; break;
                    case "style.css": type = "text/css"; break;
                    case "catalog.js":
                    case "quest-index.js":
                    case "quest-classes.js":
                    case "engine.js":
                    case "data-update.js":
                    case "app-update.js":
                    case "quests.js":
                    case "app.js": type = "text/javascript"; break;
                    default: return missing();
                }
                if (!("/assets/" + asset).equals(url.getPath())) return missing();
                try {
                    return new WebResourceResponse(type, "UTF-8", getAssets().open(asset));
                } catch (IOException error) {
                    return missing();
                }
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                finishFile(null);
                pendingFile = callback;
                Intent file = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                file.setType("*/*");
                file.addCategory(Intent.CATEGORY_OPENABLE);
                try {
                    startActivityForResult(file, OPEN_CAPTURE);
                } catch (ActivityNotFoundException error) {
                    finishFile(null);
                    notifyUser("找不到系统文件选择器");
                }
                return true;
            }
        });
        web.loadUrl(HOME);
    }

    private static boolean isGameData(Uri url) {
        if (!"https".equals(url.getScheme()) || (url.getPort() != -1 && url.getPort() != 443)) return false;
        String host = url.getHost();
        String path = url.getPath();
        if (path == null) return false;
        if ("data-cn.chaldea.center".equals(host) || "data.chaldea.center".equals(host)) {
            return path.matches("/(?:version|wars|questPhases|questPhaseDetails|mappingData|mappingPatch|servants|craftEssences|baseSkills|baseFunctions|constData)(?:\\.\\d+)?\\.json");
        }
        return ("api.atlas.chaldea.center".equals(host) || "api.atlasacademy.io".equals(host))
                && "/repo/CN/master/mstSvtCostume.json".equals(path);
    }

    private static boolean isAppAsset(Uri url) {
        return "https".equals(url.getScheme()) && HOST.equals(url.getHost()) && url.getPort() == -1;
    }

    private static WebResourceResponse missing() {
        return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found", Collections.emptyMap(),
                new ByteArrayInputStream(new byte[0]));
    }

    private void finishFile(Uri uri) {
        if (pendingFile == null) return;
        ValueCallback<Uri[]> callback = pendingFile;
        pendingFile = null;
        callback.onReceiveValue(uri == null ? null : new Uri[]{uri});
    }

    private void notifyUser(String text) {
        Toast.makeText(this, text, Toast.LENGTH_SHORT).show();
    }

    public final class ExportBridge {
        @JavascriptInterface
        public void startUpdateCheck() {
            runOnUiThread(() -> updater.check(false));
        }

        @JavascriptInterface
        public void openAppUpdate() {
            runOnUiThread(updater::open);
        }

        @JavascriptInterface
        public void openGitHubDownload() {
            runOnUiThread(updater::openGitHubDownload);
        }

        @JavascriptInterface
        public int availableMemoryMb() {
            ActivityManager manager = (ActivityManager) getSystemService(ACTIVITY_SERVICE);
            if (manager == null) return -1;
            ActivityManager.MemoryInfo info = new ActivityManager.MemoryInfo();
            manager.getMemoryInfo(info);
            if (info.lowMemory || manager.isLowRamDevice()) return 0;
            return (int) Math.max(0, (info.availMem - info.threshold) / (1024 * 1024));
        }

        @JavascriptInterface
        public void saveCsv(String csv) {
            if (csv != null) saveExport(csv.getBytes(StandardCharsets.UTF_8), "text/csv", "羁绊轮换.csv");
        }

        @JavascriptInterface
        public void saveScreenshot(String png) {
            if (png != null) saveExport(Base64.decode(png, Base64.DEFAULT), "image/png", "羁绊轮换.png");
        }
    }

    private void saveExport(byte[] contents, String mimeType, String filename) {
        runOnUiThread(() -> {
            if (pendingExport != null) return;
            Intent file = new Intent(Intent.ACTION_CREATE_DOCUMENT);
            file.setType(mimeType);
            file.addCategory(Intent.CATEGORY_OPENABLE);
            file.putExtra(Intent.EXTRA_TITLE, filename);
            pendingExport = contents;
            pendingExportName = filename;
            try {
                startActivityForResult(file, SAVE_EXPORT);
            } catch (ActivityNotFoundException error) {
                pendingExport = null;
                pendingExportName = null;
                notifyUser("找不到可保存文件的应用");
            }
        });
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == AppUpdater.ALLOW_INSTALL) {
            updater.returnedFromSettings();
            return;
        }
        Uri uri = result == RESULT_OK && data != null ? data.getData() : null;
        if (request == OPEN_CAPTURE) finishFile(uri);
        if (request != SAVE_EXPORT) return;
        byte[] contents = pendingExport;
        String filename = pendingExportName;
        pendingExport = null;
        pendingExportName = null;
        if (uri == null || contents == null) return;
        try (OutputStream stream = getContentResolver().openOutputStream(uri, "wt")) {
            if (stream == null) throw new IOException("No output stream");
            stream.write(contents);
            notifyUser("已保存 " + filename);
        } catch (IOException | SecurityException error) {
            notifyUser("无法写入所选文件");
        }
    }

    @Override
    public void onBackPressed() {
        web.evaluateJavascript("(() => {const picker = document.getElementById('card-picker');"
                + "if (!picker?.open) return false; picker.close(); return true;})()", handled -> {
            if ("true".equals(handled)) return;
            if (web.canGoBack()) web.goBack();
            else super.onBackPressed();
        });
    }

    @Override
    protected void onDestroy() {
        finishFile(null);
        updater.close();
        web.destroy();
        super.onDestroy();
    }
}
