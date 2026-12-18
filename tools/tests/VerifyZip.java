import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.zip.CRC32;
import java.util.zip.ZipFile;

class VerifyZip {
    private static byte[] read(ZipFile zip, String name) throws IOException {
        var entry = zip.getEntry(name);
        if (entry == null || entry.isDirectory()) throw new AssertionError("Missing " + name);
        try (var stream = zip.getInputStream(entry)) {
            byte[] data = stream.readAllBytes();
            var crc = new CRC32();
            crc.update(data);
            if (data.length != entry.getSize() || crc.getValue() != entry.getCrc()) {
                throw new AssertionError("Size or checksum mismatch for " + name);
            }
            return data;
        }
    }

    public static void main(String[] args) throws Exception {
        try (var android = new ZipFile(args[0]); var apple = new ZipFile(args[1])) {
            String file = "33445566-0022-4321-88AB-001122334455_original.jpg";
            byte[] original = read(android, "media/" + file);
            byte[] returned = read(apple, "media/" + file);
            if (original.length == 0 || !Arrays.equals(original, returned)) {
                throw new AssertionError("Image bytes changed during transfer");
            }
            var notes = new String(read(apple, "notes.json"), StandardCharsets.UTF_8);
            for (String field : new String[] {"안녕 Teum", "ABCDEF00-1234-4321-88AB-001122334455",
                    "2026-12-17T06:00:00Z", file}) {
                if (!notes.contains(field)) throw new AssertionError("Missing field " + field);
            }
            System.out.println("PASS Swift ZIP → Java ZipFile, matching note and " + returned.length + " image bytes");
        }
    }
}
