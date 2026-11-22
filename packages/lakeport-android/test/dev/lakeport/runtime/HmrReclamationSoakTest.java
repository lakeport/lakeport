package dev.lakeport.runtime;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.nio.file.StandardCopyOption;
import java.util.List;

/**
 * Verifies Android native HMR module reclamation (dlclose) and hot-replacement
 * quiescence/rollback/reconciliation across 120 consecutive unique ELF .so generations.
 */
public final class HmrReclamationSoakTest {
    private static int countMappedGenerations(String marker) throws IOException {
        List<String> lines = Files.readAllLines(Paths.get("/proc/self/maps"));
        java.util.Set<String> uniquePaths = new java.util.HashSet<String>();
        for (String line : lines) {
            if (line.contains(marker)) {
                int idx = line.indexOf('/');
                if (idx >= 0) uniquePaths.add(line.substring(idx).trim());
            }
        }
        return uniquePaths.size();
    }

    private static long currentRssKB() throws IOException {
        for (String line : Files.readAllLines(Paths.get("/proc/self/status"))) {
            if (line.startsWith("VmRSS:")) {
                String[] parts = line.trim().split("\\s+");
                if (parts.length >= 2) return Long.parseLong(parts[1]);
            }
        }
        return 0;
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 4) {
            throw new IllegalArgumentException("usage: HmrReclamationSoakTest <gen0.so> <gen1.so> <bad.so> <stagingDir>");
        }
        Path gen0 = Paths.get(args[0]).toAbsolutePath();
        Path gen1 = Paths.get(args[1]).toAbsolutePath();
        Path bad = Paths.get(args[2]).toAbsolutePath();
        Path staging = Paths.get(args[3]).toAbsolutePath();
        Files.createDirectories(staging);

        LakeportSession.Scheduler sched = (r, delayMs) -> {};
        LakeportSession.StorageHook storage = rev -> true;

        Path activeFile = staging.resolve("hmr-gen-0.so");
        Files.copy(gen0, activeFile, StandardCopyOption.REPLACE_EXISTING);

        Lp2Client initialClient = Lp2Client.fromModule(activeFile.toString());
        LakeportSession session = new LakeportSession(initialClient, new Wire2.Epoch(42, 1, 1), sched, storage);
        LakeportSession.Result boot = session.start();
        if (!boot.installed()) {
            throw new AssertionError("initial gen0 boot failed: " + boot.klass + " " + boot.detail);
        }
        if (session.hostEpoch.reload != 1) {
            throw new AssertionError("expected reload=1, got " + session.hostEpoch.reload);
        }
        if (session.mirror.get(13) == null) {
            throw new AssertionError("expected gen0 node 13 in mirror");
        }

        // Bad generation refusing hmr_restore must roll back and dlclose cleanly without harming live session.
        Path badCopy = staging.resolve("hmr-gen-bad.so");
        Files.copy(bad, badCopy, StandardCopyOption.REPLACE_EXISTING);
        boolean badRefused = false;
        try {
            Lp2Client badClient = Lp2Client.fromModule(badCopy.toString());
            try (LakeportSession.PreparedReplacement rep = session.prepareHotReplacement(badClient, true)) {
                rep.commit();
            }
        } catch (RuntimeException expected) {
            badRefused = true;
        }
        if (!badRefused) throw new AssertionError("bad HMR module should have been refused");
        Files.deleteIfExists(badCopy);
        if (countMappedGenerations("hmr-gen-bad.so") != 0) {
            throw new AssertionError("rejected bad .so was not dlclose'd!");
        }
        if (session.hostEpoch.reload != 1 || session.mirror.get(13) == null) {
            throw new AssertionError("live session corrupted after bad HMR refusal");
        }

        // 120 consecutive unique .so hot replacements proving dlclose reclamation & flat /proc/self/maps.
        int totalSwaps = 120;
        int mapsAt20 = -1;
        long rssAt20 = 0;
        for (int i = 1; i <= totalSwaps; i++) {
            boolean isGen1 = (i % 2 == 1);
            Path nextFile = staging.resolve("hmr-gen-" + i + ".so");
            Files.copy(isGen1 ? gen1 : gen0, nextFile, StandardCopyOption.REPLACE_EXISTING);

            Lp2Client fresh = Lp2Client.fromModule(nextFile.toString());
            LakeportSession adopted;
            try (LakeportSession.PreparedReplacement rep = session.prepareHotReplacement(fresh, true)) {
                adopted = rep.commit();
            }
            // Old client was disposed & released (dlclose'd) inside commit(); unlink old staged file now.
            Files.deleteIfExists(activeFile);
            activeFile = nextFile;
            session = adopted;

            long expectedReload = 1L + i;
            if (session.hostEpoch.reload != expectedReload) {
                throw new AssertionError("swap " + i + " expected reload " + expectedReload + ", got " + session.hostEpoch.reload);
            }
            long expectedInputId = isGen1 ? 23L : 13L;
            if (session.mirror.get(expectedInputId) == null) {
                throw new AssertionError("swap " + i + " missing shifted input node " + expectedInputId);
            }
            if (i == 20) {
                mapsAt20 = countMappedGenerations("hmr-gen-");
                rssAt20 = currentRssKB();
            }
        }
        int mapsAt120 = countMappedGenerations("hmr-gen-");
        long rssAt120 = currentRssKB();
        if (mapsAt20 != 1 || mapsAt120 != 1) {
            throw new AssertionError("ELF .so dlclose leak! mapped generations@20=" + mapsAt20 + " @120=" + mapsAt120);
        }

        session.dispose("soak-complete");
        Files.deleteIfExists(activeFile);
        int mapsAfterDispose = countMappedGenerations("hmr-gen-");
        if (mapsAfterDispose != 0) {
            throw new AssertionError("active .so still mapped after session.dispose(): " + mapsAfterDispose);
        }

        System.out.println("PASS android-jni-hmr-soak: swaps=" + totalSwaps
                + " mapped_so@20=" + mapsAt20
                + " mapped_so@120=" + mapsAt120
                + " mapped_so_after_dispose=" + mapsAfterDispose
                + " rss@20=" + rssAt20 + "KB rss@120=" + rssAt120 + "KB");
    }
}
