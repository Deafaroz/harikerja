package com.harikerja.app;

import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.print.PrintAttributes;
import android.print.PrintDocumentAdapter;
import android.print.PrintManager;
import android.provider.MediaStore;
import android.util.Base64;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;
import androidx.core.view.WindowCompat;
import androidx.webkit.WebSettingsCompat;
import androidx.webkit.WebViewFeature;
import com.getcapacitor.BridgeActivity;
import java.io.File;
import java.io.FileOutputStream;
import java.io.OutputStream;

public class MainActivity extends BridgeActivity {

    private WebView printView;

    /* Jembatan untuk halaman web: simpan file unduhan dan cetak dokumen. */
    public class NativeBridge {
        @JavascriptInterface
        public void saveFile(String filename, String base64, String mime) {
            try {
                String safe = filename == null ? "unduhan" : filename.replaceAll("[\\\\/:*?\"<>|]", "_");
                if (safe.trim().isEmpty()) safe = "unduhan";
                byte[] data = Base64.decode(base64 == null ? "" : base64, Base64.DEFAULT);
                String type = (mime == null || mime.isEmpty()) ? "application/octet-stream" : mime;
                String where;
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    ContentValues cv = new ContentValues();
                    cv.put(MediaStore.Downloads.DISPLAY_NAME, safe);
                    cv.put(MediaStore.Downloads.MIME_TYPE, type);
                    cv.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/HariKerja");
                    Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
                    if (uri == null) throw new Exception("tidak bisa membuat file");
                    OutputStream os = getContentResolver().openOutputStream(uri);
                    if (os == null) throw new Exception("tidak bisa membuka file");
                    os.write(data);
                    os.close();
                    where = "Downloads/HariKerja/" + safe;
                } else {
                    File dir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS);
                    if (dir == null) dir = new File(getFilesDir(), "Downloads");
                    if (!dir.exists()) dir.mkdirs();
                    File file = new File(dir, safe);
                    FileOutputStream fos = new FileOutputStream(file);
                    fos.write(data);
                    fos.close();
                    where = file.getAbsolutePath();
                }
                final String shown = where;
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        Toast.makeText(MainActivity.this, "Disimpan ke " + shown, Toast.LENGTH_LONG).show();
                    }
                });
            } catch (Exception e) {
                final String msg = e.getMessage() == null ? "kesalahan tak dikenal" : e.getMessage();
                runOnUiThread(new Runnable() {
                    @Override
                    public void run() {
                        Toast.makeText(MainActivity.this, "Gagal menyimpan file: " + msg, Toast.LENGTH_LONG).show();
                    }
                });
            }
        }

        @JavascriptInterface
        public void printHtml(final String html, final String title) {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    startPrint(html, title);
                }
            });
        }
    }

    private void startPrint(String html, String title) {
        try {
            if (printView != null) {
                ViewGroup parent = (ViewGroup) printView.getParent();
                if (parent != null) parent.removeView(printView);
                printView.destroy();
                printView = null;
            }
            final String job = (title == null || title.trim().isEmpty()) ? "HariKerja" : title.trim();
            final WebView wv = new WebView(this);
            printView = wv;
            wv.setVisibility(View.INVISIBLE);
            wv.setWebViewClient(new WebViewClient() {
                @Override
                public void onPageFinished(WebView view, String url) {
                    try {
                        PrintManager pm = (PrintManager) getSystemService(Context.PRINT_SERVICE);
                        if (pm == null) {
                            Toast.makeText(MainActivity.this, "Layanan cetak tidak tersedia.", Toast.LENGTH_LONG).show();
                            return;
                        }
                        PrintDocumentAdapter adapter = view.createPrintDocumentAdapter(job);
                        PrintAttributes attrs = new PrintAttributes.Builder()
                                .setMediaSize(PrintAttributes.MediaSize.ISO_A4)
                                .setColorMode(PrintAttributes.COLOR_MODE_COLOR)
                                .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                                .build();
                        pm.print(job, adapter, attrs);
                    } catch (Exception e) {
                        Toast.makeText(MainActivity.this, "Gagal membuka dialog cetak.", Toast.LENGTH_LONG).show();
                    }
                }
            });
            addContentView(wv, new ViewGroup.LayoutParams(1, 1));
            wv.loadDataWithBaseURL("https://harikerja.freebuff.site/", html, "text/html", "UTF-8", null);
        } catch (Exception e) {
            Toast.makeText(this, "Gagal menyiapkan cetak.", Toast.LENGTH_LONG).show();
        }
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        try {
            Window window = getWindow();
            window.clearFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN);
            window.clearFlags(WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS);
            WindowCompat.setDecorFitsSystemWindows(window, true);

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowInsetsController controller = window.getInsetsController();
                if (controller != null) {
                    controller.show(WindowInsets.Type.statusBars() | WindowInsets.Type.navigationBars());
                    controller.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_DEFAULT);
                }
            } else {
                View decorView = window.getDecorView();
                decorView.setSystemUiVisibility(View.SYSTEM_UI_FLAG_VISIBLE);
            }
        } catch (Exception e) {
            // Abaikan: perangkat mungkin tidak mendukung.
        }

        try {
            if (getBridge() != null && getBridge().getWebView() != null) {
                WebView webView = getBridge().getWebView();
                webView.addJavascriptInterface(new NativeBridge(), "AndroidDownload");
                if (webView.getUrl() != null) {
                    // Jembatan baru aktif setelah halaman dimuat ulang.
                    webView.reload();
                }
                if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_AUTHENTICATION)) {
                    WebSettingsCompat.setWebAuthenticationSupport(
                            webView.getSettings(),
                            WebSettingsCompat.WEB_AUTHENTICATION_SUPPORT_FOR_APP);
                }
            }
        } catch (Exception e) {
            // Abaikan: perangkat/WebView mungkin belum mendukung.
        }
    }

    @Override
    public void onDestroy() {
        if (printView != null) {
            try {
                ViewGroup parent = (ViewGroup) printView.getParent();
                if (parent != null) parent.removeView(printView);
                printView.destroy();
            } catch (Exception e) {
                // Abaikan.
            }
            printView = null;
        }
        super.onDestroy();
    }
}
