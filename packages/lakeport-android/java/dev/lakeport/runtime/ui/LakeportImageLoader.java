package dev.lakeport.runtime.ui;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ImageDecoder;
import android.graphics.Matrix;
import android.graphics.drawable.AnimatedImageDrawable;
import android.graphics.drawable.Drawable;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.util.LruCache;
import android.widget.ImageView;

import dev.lakeport.runtime.session.HostEffects;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ThreadFactory;
import java.util.concurrent.atomic.AtomicInteger;

/**
 * Asynchronous image loader for {@code <img>} ({@code lp-img}):
 * <ul>
 *   <li>Supports {@code https://} / {@code http://} (with redirect following), {@code data:} URIs
 *       (base64 and percent-encoded), and {@code assets/...} bundle paths.</li>
 *   <li>Memory {@link LruCache} + SHA-256 disk cache ({@code cacheDir/lakeport-img-cache}) +
 *       in-flight request deduplication.</li>
 *   <li>Pure-Java JPEG / WebP / TIFF EXIF tag {@code 0x0112} orientation parser + {@link Matrix}
 *       normalization ({@code 1..8}).</li>
 *   <li>API 28+ multi-frame animated GIF / WebP decoding via {@link ImageDecoder} and
 *       {@link AnimatedImageDrawable#start()} on the UI thread.</li>
 * </ul>
 */
public final class LakeportImageLoader {
    public interface Callback {
        void onLoaded(Bitmap bitmap, Drawable drawable);

        void onError(String reason);
    }

    private static final int MEMORY_CACHE_BYTES = 16 * 1024 * 1024;
    private static final int CONNECT_TIMEOUT_MS = 10_000;
    private static final int READ_TIMEOUT_MS = 15_000;
    private static final int MAX_IMAGE_BYTES = 32 * 1024 * 1024;
    private static final int MAX_REDIRECTS = 5;

    private static final LakeportImageLoader INSTANCE = new LakeportImageLoader();

    private final Object lock = new Object();
    private LruCache<String, Object> memoryCache;
    private final Map<String, List<Callback>> inFlight = new HashMap<String, List<Callback>>();
    private Handler mainHandler;

    private final ExecutorService ioPool = Executors.newFixedThreadPool(4, new ThreadFactory() {
        private final AtomicInteger seq = new AtomicInteger(1);

        @Override
        public Thread newThread(Runnable r) {
            Thread t = new Thread(r, "lakeport-img-" + seq.getAndIncrement());
            t.setDaemon(true);
            return t;
        }
    });

    public LakeportImageLoader() {}

    public static LakeportImageLoader getInstance() {
        return INSTANCE;
    }

    private LruCache<String, Object> ensureMemoryCache() {
        synchronized (lock) {
            if (memoryCache == null) {
                memoryCache = new LruCache<String, Object>(MEMORY_CACHE_BYTES) {
                    @Override
                    protected int sizeOf(String key, Object value) {
                        if (value instanceof Bitmap) {
                            return Math.max(1, ((Bitmap) value).getAllocationByteCount());
                        }
                        if (value instanceof byte[]) {
                            return Math.max(1, ((byte[]) value).length);
                        }
                        return 1;
                    }
                };
            }
            return memoryCache;
        }
    }

    private Handler ensureMainHandler() {
        synchronized (lock) {
            if (mainHandler == null) {
                mainHandler = new Handler(Looper.getMainLooper());
            }
            return mainHandler;
        }
    }

    /** Maps CSS {@code object-fit} ({@code lp-fit}) to {@link ImageView.ScaleType}. */
    public static ImageView.ScaleType scaleTypeForFit(String fit) {
        if (fit == null) return ImageView.ScaleType.CENTER_CROP;
        switch (fit.trim().toLowerCase(Locale.ROOT)) {
            case "contain":
                return ImageView.ScaleType.FIT_CENTER;
            case "fill":
                return ImageView.ScaleType.FIT_XY;
            case "none":
                return ImageView.ScaleType.CENTER;
            case "scaledown": case "scale-down":
                return ImageView.ScaleType.CENTER_INSIDE;
            case "cover":
            default:
                return ImageView.ScaleType.CENTER_CROP;
        }
    }

    /** Starts an {@link AnimatedImageDrawable} on API 28+ (must be called on the UI thread). */
    public static void startAnimatedIfNeeded(Drawable drawable) {
        if (Build.VERSION.SDK_INT >= 28 && drawable instanceof AnimatedImageDrawable) {
            ((AnimatedImageDrawable) drawable).start();
        }
    }

    /** Stops an {@link AnimatedImageDrawable} on API 28+ when detached or replaced. */
    public static void stopAnimatedIfNeeded(Drawable drawable) {
        if (Build.VERSION.SDK_INT >= 28 && drawable instanceof AnimatedImageDrawable) {
            ((AnimatedImageDrawable) drawable).stop();
        }
    }

    private static Drawable decodeAnimatedDrawableApi28(byte[] bytes) throws IOException {
        if (Build.VERSION.SDK_INT < 28) return null;
        ImageDecoder.Source source = ImageDecoder.createSource(ByteBuffer.wrap(bytes));
        Drawable drawable = ImageDecoder.decodeDrawable(source);
        if (drawable instanceof AnimatedImageDrawable) {
            return drawable;
        }
        return null;
    }

    private static Bitmap decodeBitmapFallbackApi28(byte[] bytes) throws IOException {
        if (Build.VERSION.SDK_INT < 28) return null;
        ImageDecoder.Source source = ImageDecoder.createSource(ByteBuffer.wrap(bytes));
        return ImageDecoder.decodeBitmap(source);
    }

    /** Asynchronously loads {@code rawSrc} and delivers a {@link Bitmap} or {@link Drawable} on the main thread. */
    public void load(final Context context, final String rawSrc, final Callback callback) {
        load(context, rawSrc, true, callback);
    }

    /** Asynchronously loads {@code rawSrc}, optionally applying EXIF orientation ({@code image-orientation}). */
    public void load(final Context context, final String rawSrc, final boolean applyExif, final Callback callback) {
        if (callback == null) return;
        if (rawSrc == null || rawSrc.trim().isEmpty()) {
            callback.onError("empty_src");
            return;
        }
        final String src = rawSrc.trim();
        final String cacheKey = applyExif ? src : ("noexif:" + src);
        final LruCache<String, Object> cache = ensureMemoryCache();
        Object cached = cache.get(cacheKey);
        if (cached instanceof Bitmap) {
            final Bitmap bmp = (Bitmap) cached;
            if (!bmp.isRecycled()) {
                postMain(() -> callback.onLoaded(bmp, null));
                return;
            }
            cache.remove(cacheKey);
        } else if (cached instanceof byte[]) {
            final byte[] animBytes = (byte[]) cached;
            ioPool.execute(() -> {
                try {
                    final Drawable d = decodeAnimatedDrawableApi28(animBytes);
                    if (d != null) {
                        postMain(() -> callback.onLoaded(null, d));
                        return;
                    }
                } catch (Throwable ignored) {
                }
                Bitmap bmp = decodeStatic(animBytes, applyExif);
                if (bmp != null) {
                    postMain(() -> callback.onLoaded(bmp, null));
                } else {
                    postMain(() -> callback.onError("decode_failed"));
                }
            });
            return;
        }

        synchronized (lock) {
            List<Callback> waiters = inFlight.get(cacheKey);
            if (waiters != null) {
                waiters.add(callback);
                return;
            }
            waiters = new ArrayList<Callback>(2);
            waiters.add(callback);
            inFlight.put(cacheKey, waiters);
        }

        final Context appCtx = context != null ? context.getApplicationContext() : null;
        final Context effectiveCtx = appCtx != null ? appCtx : context;
        ioPool.execute(() -> {
            try {
                byte[] bytes = fetchBytes(effectiveCtx, src);
                if (bytes == null || bytes.length == 0) {
                    finishInFlightError(cacheKey, "empty_image_bytes");
                    return;
                }
                if (Build.VERSION.SDK_INT >= 28 && isPossiblyAnimated(bytes)) {
                    try {
                        Drawable firstDrawable = decodeAnimatedDrawableApi28(bytes);
                        if (firstDrawable != null) {
                            cache.put(cacheKey, bytes);
                            finishInFlightAnimated(cacheKey, bytes, firstDrawable);
                            return;
                        }
                    } catch (Throwable ignored) {
                    }
                }
                Bitmap bmp = decodeStatic(bytes, applyExif);
                if (bmp == null) {
                    finishInFlightError(cacheKey, "decode_failed");
                    return;
                }
                cache.put(cacheKey, bmp);
                finishInFlightBitmap(cacheKey, bmp);
            } catch (Throwable t) {
                String msg = t.getMessage() != null ? t.getMessage() : t.getClass().getSimpleName();
                finishInFlightError(cacheKey, msg);
            }
        });
    }

    private void postMain(Runnable r) {
        Handler h = ensureMainHandler();
        if (Looper.myLooper() == Looper.getMainLooper()) {
            r.run();
        } else {
            h.post(r);
        }
    }

    private List<Callback> drainWaiters(String src) {
        synchronized (lock) {
            return inFlight.remove(src);
        }
    }

    private void finishInFlightBitmap(String src, final Bitmap bmp) {
        final List<Callback> waiters = drainWaiters(src);
        if (waiters == null || waiters.isEmpty()) return;
        ensureMainHandler().post(() -> {
            for (Callback cb : waiters) {
                cb.onLoaded(bmp, null);
            }
        });
    }

    private void finishInFlightAnimated(String src, final byte[] bytes, final Drawable firstDrawable) {
        final List<Callback> waiters = drainWaiters(src);
        if (waiters == null || waiters.isEmpty()) return;
        final List<Drawable> drawables = new ArrayList<Drawable>(waiters.size());
        drawables.add(firstDrawable);
        for (int i = 1; i < waiters.size(); i++) {
            Drawable extra = null;
            try {
                extra = decodeAnimatedDrawableApi28(bytes);
            } catch (Throwable ignored) {
            }
            drawables.add(extra != null ? extra : firstDrawable);
        }
        ensureMainHandler().post(() -> {
            for (int i = 0; i < waiters.size(); i++) {
                waiters.get(i).onLoaded(null, drawables.get(i));
            }
        });
    }

    private void finishInFlightError(String src, final String reason) {
        final List<Callback> waiters = drainWaiters(src);
        if (waiters == null || waiters.isEmpty()) return;
        ensureMainHandler().post(() -> {
            for (Callback cb : waiters) {
                cb.onError(reason);
            }
        });
    }

    private static Bitmap decodeStatic(byte[] bytes, boolean applyExif) {
        Bitmap bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.length);
        if (bmp != null) {
            if (!applyExif) return bmp;
            int orientation = parseExifOrientation(bytes);
            return applyExifOrientation(bmp, orientation);
        }
        try {
            return decodeBitmapFallbackApi28(bytes);
        } catch (Throwable ignored) {
            return null;
        }
    }

    /** Applies EXIF tag {@code 0x0112} orientation ({@code 1..8}) using {@link Matrix}. */
    public static Bitmap applyExifOrientation(Bitmap bmp, int orientation) {
        if (bmp == null || orientation <= 1 || orientation > 8) return bmp;
        int w = bmp.getWidth();
        int h = bmp.getHeight();
        if (w <= 0 || h <= 0) return bmp;
        Matrix m = new Matrix();
        switch (orientation) {
            case 2: // Flip horizontal
                m.setScale(-1f, 1f);
                break;
            case 3: // Rotate 180
                m.setRotate(180f);
                break;
            case 4: // Flip vertical
                m.setRotate(180f);
                m.postScale(-1f, 1f);
                break;
            case 5: // Transpose (90 CW + flip horizontal)
                m.setRotate(90f);
                m.postScale(-1f, 1f);
                break;
            case 6: // Rotate 90 CW
                m.setRotate(90f);
                break;
            case 7: // Transverse (270 CW + flip horizontal)
                m.setRotate(270f);
                m.postScale(-1f, 1f);
                break;
            case 8: // Rotate 270 CW
                m.setRotate(270f);
                break;
            default:
                return bmp;
        }
        try {
            return Bitmap.createBitmap(bmp, 0, 0, w, h, m, true);
        } catch (OutOfMemoryError oom) {
            return bmp;
        }
    }

    private static byte[] fetchBytes(Context context, String src) throws IOException {
        String lower = src.toLowerCase(Locale.ROOT);
        if (lower.startsWith("data:")) {
            byte[] decoded = decodeDataUri(src);
            if (decoded == null) throw new IOException("invalid_data_uri");
            return decoded;
        }
        if (lower.startsWith("http://") || lower.startsWith("https://")) {
            File diskFile = diskCacheFile(context, src);
            if (diskFile != null && diskFile.isFile() && diskFile.length() > 0) {
                try {
                    return readFileBytes(diskFile);
                } catch (IOException ignored) {
                }
            }
            byte[] netBytes = downloadHttpWithRedirects(src);
            if (diskFile != null && netBytes.length > 0) {
                writeDiskCacheAtomically(diskFile, netBytes);
            }
            return netBytes;
        }
        return readAssetBytes(context, src);
    }

    private static File diskCacheFile(Context context, String url) {
        if (context == null) return null;
        File base = context.getCacheDir();
        if (base == null) return null;
        File dir = new File(base, "lakeport-img-cache");
        if (!dir.exists() && !dir.mkdirs() && !dir.isDirectory()) return null;
        return new File(dir, sha256Hex(url));
    }

    private static byte[] readFileBytes(File f) throws IOException {
        long len = f.length();
        if (len <= 0 || len > MAX_IMAGE_BYTES) throw new IOException("invalid_cache_length");
        try (InputStream in = new FileInputStream(f)) {
            return readStreamBounded(in, MAX_IMAGE_BYTES);
        }
    }

    private static void writeDiskCacheAtomically(File target, byte[] bytes) {
        File parent = target.getParentFile();
        if (parent == null) return;
        File tmp = new File(parent, target.getName() + ".tmp." + Thread.currentThread().getId());
        try (FileOutputStream fos = new FileOutputStream(tmp)) {
            fos.write(bytes);
            fos.flush();
        } catch (IOException e) {
            tmp.delete();
            return;
        }
        if (!tmp.renameTo(target)) {
            tmp.delete();
        }
    }

    private static byte[] downloadHttpWithRedirects(String initialUrl) throws IOException {
        URL current = new URL(initialUrl);
        for (int hop = 0; hop <= MAX_REDIRECTS; hop++) {
            String protocol = current.getProtocol();
            if (!"http".equalsIgnoreCase(protocol) && !"https".equalsIgnoreCase(protocol)) {
                throw new IOException("unsupported_protocol:" + protocol);
            }
            HttpURLConnection conn = (HttpURLConnection) current.openConnection();
            try {
                conn.setInstanceFollowRedirects(false);
                conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
                conn.setReadTimeout(READ_TIMEOUT_MS);
                conn.setUseCaches(true);
                conn.setRequestMethod("GET");
                int code = conn.getResponseCode();
                if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                    String loc = conn.getHeaderField("Location");
                    if (loc == null || loc.trim().isEmpty()) {
                        throw new IOException("redirect_missing_location");
                    }
                    current = new URL(current, loc.trim());
                    continue;
                }
                if (code < 200 || code >= 300) {
                    throw new IOException("http_" + code);
                }
                try (InputStream in = conn.getInputStream()) {
                    if (in == null) throw new IOException("empty_http_body");
                    return readStreamBounded(in, MAX_IMAGE_BYTES);
                }
            } finally {
                conn.disconnect();
            }
        }
        throw new IOException("too_many_redirects");
    }

    private static byte[] readAssetBytes(Context context, String raw) throws IOException {
        if (context == null || context.getAssets() == null) throw new IOException("no_assets_context");
        String rel = raw.trim();
        if (rel.isEmpty() || rel.contains("..")) throw new IOException("invalid_asset_path");
        while (rel.startsWith("/")) rel = rel.substring(1);
        if (rel.startsWith("assets/")) rel = rel.substring(7);
        String[] candidates = { "assets/" + rel, rel };
        for (String cand : candidates) {
            try (InputStream in = context.getAssets().open(cand)) {
                return readStreamBounded(in, MAX_IMAGE_BYTES);
            } catch (IOException ignored) {
            }
        }
        throw new IOException("asset_not_found:" + rel);
    }

    private static byte[] readStreamBounded(InputStream in, int maxBytes) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream(8192);
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) != -1) {
            if (out.size() + n > maxBytes) {
                throw new IOException("image_exceeds_max_bytes");
            }
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }

    /* ------------------------------ Pure-Java Helpers (Host JVM Testable) ------------------------------ */

    /** Computes lowercase hex SHA-256 digest of {@code input}. */
    public static String sha256Hex(String input) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] digest = md.digest((input != null ? input : "").getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder(digest.length * 2);
            for (byte b : digest) {
                int v = b & 0xFF;
                sb.append(Character.forDigit(v >>> 4, 16));
                sb.append(Character.forDigit(v & 0x0F, 16));
            }
            return sb.toString();
        } catch (Exception e) {
            throw new IllegalStateException("SHA-256 unavailable", e);
        }
    }

    /**
     * Pure-Java RFC 2397 {@code data:} URI decoder supporting both {@code ;base64} and
     * percent-encoded payloads. Returns {@code null} if malformed.
     */
    public static byte[] decodeDataUri(String uri) {
        if (uri == null || uri.length() < 5) return null;
        if (!uri.regionMatches(true, 0, "data:", 0, 5)) return null;
        int comma = uri.indexOf(',', 5);
        if (comma < 0) return null;
        String meta = uri.substring(5, comma).trim().toLowerCase(Locale.ROOT);
        String payload = uri.substring(comma + 1);
        boolean isBase64 = false;
        if (!meta.isEmpty()) {
            String[] params = meta.split(";");
            for (String p : params) {
                if ("base64".equals(p.trim())) {
                    isBase64 = true;
                    break;
                }
            }
        }
        if (isBase64) {
            String cleaned = payload.indexOf('%') >= 0
                    ? new String(percentDecodeBytes(payload), StandardCharsets.US_ASCII)
                    : payload;
            return HostEffects.base64Decode(cleaned);
        }
        return percentDecodeBytes(payload);
    }

    private static byte[] percentDecodeBytes(String s) {
        ByteArrayOutputStream out = new ByteArrayOutputStream(s.length());
        int n = s.length();
        int i = 0;
        while (i < n) {
            char c = s.charAt(i);
            if (c == '%' && i + 2 < n) {
                int hi = Character.digit(s.charAt(i + 1), 16);
                int lo = Character.digit(s.charAt(i + 2), 16);
                if (hi >= 0 && lo >= 0) {
                    out.write((hi << 4) | lo);
                    i += 3;
                    continue;
                }
            }
            if (c < 0x80) {
                out.write(c);
                i++;
            } else {
                int cp = Character.codePointAt(s, i);
                byte[] utf8 = new String(Character.toChars(cp)).getBytes(StandardCharsets.UTF_8);
                out.write(utf8, 0, utf8.length);
                i += Character.charCount(cp);
            }
        }
        return out.toByteArray();
    }

    /** Heuristic check for animated GIF ({@code GIF87a}/{@code GIF89a}) or animated WebP ({@code VP8X}/{@code ANIM}). */
    public static boolean isPossiblyAnimated(byte[] bytes) {
        if (bytes == null || bytes.length < 12) return false;
        // GIF87a or GIF89a
        if (bytes[0] == 'G' && bytes[1] == 'I' && bytes[2] == 'F'
                && bytes[3] == '8' && (bytes[4] == '7' || bytes[4] == '9') && bytes[5] == 'a') {
            return true;
        }
        // WebP RIFF....WEBP with VP8X animation bit (0x02)
        if (bytes[0] == 'R' && bytes[1] == 'I' && bytes[2] == 'F' && bytes[3] == 'F'
                && bytes[8] == 'W' && bytes[9] == 'E' && bytes[10] == 'B' && bytes[11] == 'P') {
            if (bytes.length >= 21 && bytes[12] == 'V' && bytes[13] == 'P' && bytes[14] == '8' && bytes[15] == 'X') {
                return (bytes[20] & 0x02) != 0;
            }
        }
        return false;
    }

    /**
     * Pure-Java EXIF tag {@code 0x0112} orientation parser ({@code 1..8}, defaulting to {@code 1}).
     * Supports JPEG ({@code APP1 Exif\0\0}), WebP ({@code RIFF....WEBP EXIF} chunk), and raw TIFF headers.
     */
    public static int parseExifOrientation(byte[] bytes) {
        if (bytes == null || bytes.length < 8) return 1;
        // 1. Raw TIFF (II\0* or MM\0*)
        if (isTiffMagic(bytes, 0, bytes.length)) {
            return parseTiffOrientation(bytes, 0, bytes.length);
        }
        // 2. JPEG (0xFF 0xD8 SOI)
        if ((bytes[0] & 0xFF) == 0xFF && (bytes[1] & 0xFF) == 0xD8) {
            return parseJpegExifOrientation(bytes);
        }
        // 3. WebP (RIFF....WEBP)
        if (bytes.length >= 12
                && bytes[0] == 'R' && bytes[1] == 'I' && bytes[2] == 'F' && bytes[3] == 'F'
                && bytes[8] == 'W' && bytes[9] == 'E' && bytes[10] == 'B' && bytes[11] == 'P') {
            return parseWebpExifOrientation(bytes);
        }
        return 1;
    }

    private static int parseJpegExifOrientation(byte[] bytes) {
        int len = bytes.length;
        int pos = 2;
        while (pos + 1 < len) {
            if ((bytes[pos] & 0xFF) != 0xFF) return 1;
            while (pos < len && (bytes[pos] & 0xFF) == 0xFF) {
                pos++;
            }
            if (pos >= len) return 1;
            int marker = bytes[pos++] & 0xFF;
            if (marker == 0xD9 || marker == 0xDA) {
                // EOI or SOS (entropy-coded image scan begins)
                return 1;
            }
            if (marker == 0x00 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8)) {
                continue;
            }
            if (pos + 2 > len) return 1;
            int segLen = ((bytes[pos] & 0xFF) << 8) | (bytes[pos + 1] & 0xFF);
            if (segLen < 2 || pos + segLen > len) return 1;
            if (marker == 0xE1 && segLen >= 16) {
                int payloadStart = pos + 2;
                if (bytes[payloadStart] == 'E' && bytes[payloadStart + 1] == 'x'
                        && bytes[payloadStart + 2] == 'i' && bytes[payloadStart + 3] == 'f'
                        && bytes[payloadStart + 4] == 0 && bytes[payloadStart + 5] == 0) {
                    int tiffStart = payloadStart + 6;
                    int tiffLen = segLen - 8;
                    int ori = parseTiffOrientation(bytes, tiffStart, tiffLen);
                    if (ori >= 1 && ori <= 8) return ori;
                }
            }
            pos += segLen;
        }
        return 1;
    }

    private static int parseWebpExifOrientation(byte[] bytes) {
        int len = bytes.length;
        int pos = 12;
        while (pos + 8 <= len) {
            boolean isExif = bytes[pos] == 'E' && bytes[pos + 1] == 'X'
                    && bytes[pos + 2] == 'I' && bytes[pos + 3] == 'F';
            long chunkSize = readU32LE(bytes, pos + 4);
            int dataStart = pos + 8;
            if (chunkSize < 0 || dataStart + chunkSize > len) return 1;
            int size = (int) chunkSize;
            if (isExif && size >= 8) {
                if (size >= 14 && bytes[dataStart] == 'E' && bytes[dataStart + 1] == 'x'
                        && bytes[dataStart + 2] == 'i' && bytes[dataStart + 3] == 'f'
                        && bytes[dataStart + 4] == 0 && bytes[dataStart + 5] == 0) {
                    return parseTiffOrientation(bytes, dataStart + 6, size - 6);
                }
                return parseTiffOrientation(bytes, dataStart, size);
            }
            int step = size + (size & 1);
            if (dataStart + step < dataStart) return 1;
            pos = dataStart + step;
        }
        return 1;
    }

    private static boolean isTiffMagic(byte[] b, int offset, int avail) {
        if (avail < 8 || offset + 8 > b.length) return false;
        if (b[offset] == 'I' && b[offset + 1] == 'I') {
            return readU16(b, offset + 2, true) == 42;
        }
        if (b[offset] == 'M' && b[offset + 1] == 'M') {
            return readU16(b, offset + 2, false) == 42;
        }
        return false;
    }

    private static int parseTiffOrientation(byte[] b, int tiffStart, int tiffLen) {
        if (tiffStart < 0 || tiffLen < 8 || tiffStart + tiffLen > b.length) return 1;
        final boolean le;
        if (b[tiffStart] == 'I' && b[tiffStart + 1] == 'I') {
            le = true;
        } else if (b[tiffStart] == 'M' && b[tiffStart + 1] == 'M') {
            le = false;
        } else {
            return 1;
        }
        if (readU16(b, tiffStart + 2, le) != 42) return 1;
        long ifdOffset = readU32(b, tiffStart + 4, le);
        if (ifdOffset < 8 || ifdOffset + 2 > tiffLen) return 1;
        int dirPos = tiffStart + (int) ifdOffset;
        int entryCount = readU16(b, dirPos, le);
        int entriesStart = dirPos + 2;
        int tiffEnd = tiffStart + tiffLen;
        for (int i = 0; i < entryCount; i++) {
            int entryPos = entriesStart + i * 12;
            if (entryPos + 12 > tiffEnd) break;
            int tag = readU16(b, entryPos, le);
            if (tag == 0x0112) {
                int fieldType = readU16(b, entryPos + 2, le);
                int val = (fieldType == 4)
                        ? (int) readU32(b, entryPos + 8, le)
                        : readU16(b, entryPos + 8, le);
                return (val >= 1 && val <= 8) ? val : 1;
            }
        }
        return 1;
    }

    private static int readU16(byte[] b, int pos, boolean le) {
        int b0 = b[pos] & 0xFF;
        int b1 = b[pos + 1] & 0xFF;
        return le ? ((b1 << 8) | b0) : ((b0 << 8) | b1);
    }

    private static long readU32(byte[] b, int pos, boolean le) {
        long b0 = b[pos] & 0xFFL;
        long b1 = b[pos + 1] & 0xFFL;
        long b2 = b[pos + 2] & 0xFFL;
        long b3 = b[pos + 3] & 0xFFL;
        return le
                ? ((b3 << 24) | (b2 << 16) | (b1 << 8) | b0)
                : ((b0 << 24) | (b1 << 16) | (b2 << 16 >>> 8) | b3);
    }

    private static long readU32LE(byte[] b, int pos) {
        return ((b[pos + 3] & 0xFFL) << 24)
                | ((b[pos + 2] & 0xFFL) << 16)
                | ((b[pos + 1] & 0xFFL) << 8)
                | (b[pos] & 0xFFL);
    }
}
