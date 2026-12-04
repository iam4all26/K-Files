package com.kfiles.mediasave;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.webkit.MimeTypeMap;

import androidx.annotation.NonNull;

import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Locale;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Saves a file into Downloads/<folder> using MediaStore, so no storage permission is needed on Android 10+. */
public class MediaSavePlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private Context context;
    private final Handler main = new Handler(Looper.getMainLooper());

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "kfiles/media_save");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        if (channel != null) channel.setMethodCallHandler(null);
        channel = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull final MethodChannel.Result result) {
        if (!"saveToDownloads".equals(call.method)) {
            result.notImplemented();
            return;
        }
        final String path = call.argument("path");
        final String name = call.argument("name");
        String f = call.argument("folder");
        final String folder = (f == null || f.isEmpty()) ? "KFiles" : f;
        if (path == null || name == null) {
            result.error("BAD_ARGS", "path and name are required", null);
            return;
        }
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    final String out = save(path, name, folder);
                    main.post(new Runnable() {
                        @Override
                        public void run() {
                            result.success(out);
                        }
                    });
                } catch (final Exception e) {
                    main.post(new Runnable() {
                        @Override
                        public void run() {
                            result.error("SAVE_FAILED", String.valueOf(e.getMessage()), null);
                        }
                    });
                }
            }
        }).start();
    }

    private String mimeFor(String name) {
        int dot = name.lastIndexOf('.');
        if (dot >= 0 && dot < name.length() - 1) {
            String m = MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase(Locale.ROOT));
            if (m != null) return m;
        }
        return "application/octet-stream";
    }

    private String save(String path, String name, String folder) throws Exception {
        if (Build.VERSION.SDK_INT < 29) {
            throw new Exception("Saving to Downloads needs Android 10 or newer.");
        }
        File src = new File(path);
        if (!src.exists()) throw new Exception("The downloaded file was not found.");
        ContentResolver resolver = context.getContentResolver();
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.MIME_TYPE, mimeFor(name));
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/" + folder);
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
        if (uri == null) throw new Exception("Could not create the file in Downloads.");
        try {
            OutputStream os = resolver.openOutputStream(uri);
            if (os == null) throw new Exception("Could not open the file in Downloads.");
            InputStream in = new FileInputStream(src);
            try {
                byte[] buf = new byte[65536];
                int n;
                while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
                os.flush();
            } finally {
                in.close();
                os.close();
            }
            ContentValues done = new ContentValues();
            done.put(MediaStore.MediaColumns.IS_PENDING, 0);
            resolver.update(uri, done, null, null);
        } catch (Exception e) {
            resolver.delete(uri, null, null);
            throw e;
        }
        return "Downloads/" + folder + "/" + name;
    }
}
