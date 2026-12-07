package com.kfiles.pdf;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.pdf.PdfRenderer;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;

import androidx.annotation.NonNull;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Page count, page sizes and page images of a PDF, using Android's built-in PdfRenderer (no extra libraries). */
public class PdfPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private final Handler main = new Handler(Looper.getMainLooper());
    // PdfRenderer allows one open page at a time, so all work runs one task after another.
    private final ExecutorService worker = Executors.newSingleThreadExecutor();

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        channel = new MethodChannel(binding.getBinaryMessenger(), "kfiles/pdf");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        worker.shutdown();
    }

    @Override
    public void onMethodCall(@NonNull final MethodCall call, @NonNull final MethodChannel.Result result) {
        final String path = call.argument("path");
        if (path == null) {
            result.error("BAD_ARGS", "No file was given.", null);
            return;
        }
        final String method = call.method;
        final Integer page = call.argument("page");
        final Integer width = call.argument("width");
        worker.execute(new Runnable() {
            @Override
            public void run() {
                try {
                    final Object out;
                    if ("info".equals(method)) out = info(path);
                    else if ("render".equals(method)) out = render(path, page == null ? 0 : page, width == null ? 800 : width);
                    else {
                        main.post(new Runnable() { public void run() { result.notImplemented(); } });
                        return;
                    }
                    main.post(new Runnable() { public void run() { result.success(out); } });
                } catch (final SecurityException e) {
                    main.post(new Runnable() { public void run() { result.error("PROTECTED", "This PDF is password protected.", null); } });
                } catch (final Throwable e) {
                    final String m = e.getMessage() == null ? "This PDF cannot be opened." : e.getMessage();
                    main.post(new Runnable() { public void run() { result.error("PDF_ERROR", m, null); } });
                }
            }
        });
    }

    private PdfRenderer open(String path, ParcelFileDescriptor[] holder) throws Exception {
        ParcelFileDescriptor fd = ParcelFileDescriptor.open(new File(path), ParcelFileDescriptor.MODE_READ_ONLY);
        holder[0] = fd;
        return new PdfRenderer(fd);
    }

    private Map<String, Object> info(String path) throws Exception {
        ParcelFileDescriptor[] h = new ParcelFileDescriptor[1];
        PdfRenderer r = null;
        try {
            r = open(path, h);
            int n = r.getPageCount();
            List<Double> sizes = new ArrayList<>();
            for (int i = 0; i < n; i++) {
                PdfRenderer.Page p = r.openPage(i);
                try {
                    sizes.add((double) p.getWidth());
                    sizes.add((double) p.getHeight());
                } finally {
                    p.close();
                }
            }
            Map<String, Object> m = new HashMap<>();
            m.put("pages", n);
            m.put("sizes", sizes);
            return m;
        } finally {
            if (r != null) r.close();
            if (h[0] != null) h[0].close();
        }
    }

    private byte[] render(String path, int index, int widthPx) throws Exception {
        ParcelFileDescriptor[] h = new ParcelFileDescriptor[1];
        PdfRenderer r = null;
        try {
            r = open(path, h);
            if (index < 0 || index >= r.getPageCount()) throw new IllegalArgumentException("That page does not exist.");
            PdfRenderer.Page p = r.openPage(index);
            Bitmap bmp = null;
            try {
                int w = Math.max(200, Math.min(widthPx, 2400));
                int hgt = Math.max(1, Math.round(w * (float) p.getHeight() / (float) p.getWidth()));
                // Keep one page image under about 40 MB of memory.
                while ((long) w * hgt * 4L > 40L * 1024 * 1024 && w > 300) {
                    w = (int) (w * 0.8f);
                    hgt = Math.max(1, Math.round(w * (float) p.getHeight() / (float) p.getWidth()));
                }
                bmp = Bitmap.createBitmap(w, hgt, Bitmap.Config.ARGB_8888);
                bmp.eraseColor(Color.WHITE);   // the renderer draws on top of this, pages are not transparent
                p.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY);
                ByteArrayOutputStream bos = new ByteArrayOutputStream();
                bmp.compress(Bitmap.CompressFormat.JPEG, 90, bos);
                return bos.toByteArray();
            } finally {
                p.close();
                if (bmp != null) bmp.recycle();
            }
        } finally {
            if (r != null) r.close();
            if (h[0] != null) h[0].close();
        }
    }
}
