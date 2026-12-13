package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

public final class Main {
    public static void main(String[] args) {
        // Windows console code pages must not override the UTF-8 PowerShell pipeline.
        System.setOut(new java.io.PrintStream(System.out, true, StandardCharsets.UTF_8));
        System.setErr(new java.io.PrintStream(System.err, true, StandardCharsets.UTF_8));
        try {
            if (args.length < 4 || args.length > 5 || (args.length == 5
                    && !args[4].equals("--dry-run") && !args[4].equals("--prepare-only"))) {
                throw new IllegalArgumentException("Usage: <project-root> <source.json> <system-prompt> <output-dir> [--dry-run]");
            }
            ObjectMapper json = new ObjectMapper();
            var source = json.readTree(Files.readString(Path.of(args[1]), StandardCharsets.UTF_8));
            var menus = source.has("menus") ? source.get("menus") : json.createArrayNode().add(source);
            String prompt = Files.readString(Path.of(args[2]), StandardCharsets.UTF_8);
            boolean dryRun = args.length == 5;
            Path output = Path.of(args[3]);
            Files.createDirectories(output);
            com.fasterxml.jackson.databind.node.ObjectNode summary;
            try (var channel = java.nio.channels.FileChannel.open(output.resolve("report-generation.lock"),
                    java.nio.file.StandardOpenOption.CREATE, java.nio.file.StandardOpenOption.WRITE);
                 var lock = channel.tryLock()) {
                if (lock == null) throw new IllegalStateException("Another report generation is using this output directory.");
                summary = new BatchGenerator(new OpenAiReportClient(Path.of(args[0]))).run(menus, prompt, output, dryRun);
            }
            if (summary.path("counts").path("failed").asInt() > 0 || summary.path("counts").path("needs_review").asInt() > 0) {
                System.exit(1);
            }
        } catch (Exception e) {
            System.err.println("Report generation failed: " + e.getMessage());
            System.exit(1);
        }
    }
}
