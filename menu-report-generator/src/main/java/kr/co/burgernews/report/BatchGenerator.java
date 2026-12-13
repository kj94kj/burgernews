package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.MessageDigest;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.Set;
import java.util.UUID;

final class BatchGenerator {
    private static final ObjectMapper JSON = new ObjectMapper();
    private final ReportClient client;
    BatchGenerator(ReportClient client) { this.client = client; }

    ObjectNode run(JsonNode sources, String prompt, Path output, boolean dryRun) throws IOException {
        if (!sources.isArray()) throw new IllegalArgumentException("Expected menus array.");
        if (prompt.isBlank()) throw new IllegalArgumentException("System prompt is empty.");
        String runId = OffsetDateTime.now(ZoneId.of("Asia/Seoul")).format(DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss-SSS"))
                + "-" + UUID.randomUUID().toString().substring(0, 8);
        Path runDirectory = output.resolve("runs").resolve(runId);
        Files.createDirectories(runDirectory);
        writeJson(runDirectory.resolve("source.json"), sources);
        Files.writeString(runDirectory.resolve("system-prompt.txt"), prompt, StandardCharsets.UTF_8);
        ObjectNode summary = JSON.createObjectNode();
        summary.put("runId", runId);
        summary.put("dryRun", dryRun);
        summary.put("startedAt", now());
        var results = summary.putArray("results");
        Set<String> seen = new HashSet<>();
        int apiCalls = 0;
        for (JsonNode source : sources) {
            String identity = source.path("newMenu").path("Brand").asText() + "|" + source.path("newMenu").path("Key").asText();
            if (!seen.add(identity)) continue;
            String fileId = sha256(identity.getBytes(StandardCharsets.UTF_8));
            Path attempt = runDirectory.resolve(fileId);
            Files.createDirectories(attempt);
            ObjectNode fallback = JSON.createObjectNode().put("menuKey", identity)
                    .put("brand", source.path("newMenu").path("Brand").asText());
            fallback.putObject("newMenu").put("name", source.path("newMenu").path("Name").asText())
                    .putNull("priceWon").putNull("weightG");
            fallback.putObject("representative").put("name", source.path("representative").path("Name").asText())
                    .putNull("priceWon").putNull("weightG");
            fallback.putObject("comparison");
            fallback.putArray("priceComparisonWarnings");
            ObjectNode document = ReportDocument.create(fallback);
            document.put("status", "failed");
            ObjectNode metrics = JSON.createObjectNode().put("apiCallsAttempted", 0);
            Path published = null;
            try {
                ObjectNode data = ReportData.from(source);
                document = ReportDocument.create(data);
                document.put("attemptedAt", now());
                published = output.resolve(data.path("brand").asText()).resolve(fileId);
                writeJson(attempt.resolve("input.json"), data);
                var missing = new java.util.ArrayList<String>();
                for (String section : java.util.List.of("newMenu", "representative")) {
                    for (String field : java.util.List.of("priceWon", "weightG")) {
                        if (!data.path(section).path(field).isNumber()) missing.add(section + "." + field);
                    }
                }
                if (!missing.isEmpty()) throw new WaitingForData(String.join(", ", missing));
                ReportClient.ImageAsset image = null;
                String url = data.path("newMenu").path("officialImageUrl").asText();
                if (!url.isBlank()) {
                    OpenAiReportClient.officialImageUri(data.path("brand").asText(), url);
                    if (!dryRun) image = client.image(data.path("brand").asText(), url);
                }
                String fingerprint = fingerprint(data, prompt, image == null ? (url.isBlank() ? "missing" : "unverified") : image.sha256());
                document.put("inputFingerprint", fingerprint);
                document.put("imageContentChecked", !dryRun || url.isBlank());
                document.put("imageCount", image == null ? 0 : 1);
                if (image != null) {
                    document.put("imageSha256", image.sha256());
                    String extension = switch (image.mimeType()) { case "image/jpeg" -> "jpg"; case "image/gif" -> "gif"; default -> "png"; };
                    Files.write(attempt.resolve("product." + extension), image.bytes());
                }
                if (dryRun) {
                    document.put("status", "prepared");
                    document.put("imageAvailable", !url.isBlank());
                } else if (cached(published, fingerprint)) {
                    document = (ObjectNode) JSON.readTree(Files.readString(published.resolve("report.json"), StandardCharsets.UTF_8));
                    document.put("status", "skipped");
                    document.put("skipReason", "Successful report and semantic inputs, image bytes, prompt and settings are unchanged.");
                } else {
                    ReportClient.Generation generated = client.generate(data, prompt, image);
                    metrics = generated.metrics();
                    writeJson(attempt.resolve("response.json"), generated.response());
                    document.set("metrics", metrics);
                    document.put("responseModel", metrics.path("responseModel").asText(""));
                    document.set("tokenUsage", metrics.path("usage").deepCopy());
                    if (!generated.text().isBlank()) {
                        document.put("generatedAt", now());
                        boolean valid = ReportDocument.applyText(document, generated.text());
                        document.put("status", metrics.path("complete").asBoolean() && valid ? "success" : "needs_review");
                        if (!"success".equals(document.path("status").asText())) {
                            document.put("error", "Incomplete response, missing/duplicate sections, or report outside 400~600 characters. No retry performed.");
                        }
                        Files.writeString(attempt.resolve("report.txt"), document.path("reportText").asText() + "\n", StandardCharsets.UTF_8);
                    } else {
                        document.put("status", "failed");
                        document.put("error", metrics.path("error").asText("OpenAI returned no report text. No retry performed."));
                    }
                    if ("success".equals(document.path("status").asText())) {
                        Files.createDirectories(published);
                        Files.writeString(published.resolve("report.txt"), document.path("reportText").asText() + "\n", StandardCharsets.UTF_8);
                        writeJson(published.resolve("report.json"), document);
                    }
                    System.out.println(document.path("reportText").asText(""));
                }
            } catch (WaitingForData e) {
                document.put("status", "waiting_for_data");
                document.put("waitingReason", "Missing price/weight: " + e.getMessage());
            } catch (Exception e) {
                document.put("status", "failed");
                document.put("errorType", e.getClass().getSimpleName());
                document.put("error", e.getMessage() == null ? "Menu report generation failed." : e.getMessage());
                if (e instanceof OpenAiReportClient.ApiFailure failure) {
                    metrics.put("apiCallsAttempted", 1);
                    metrics.put("responseTimeMs", failure.elapsedMs);
                }
                // A failed regeneration never replaces a previously successful published report.
            }
            writeJson(attempt.resolve("report.json"), document);
            writeJson(attempt.resolve("metrics.json"), metrics);
            ObjectNode row = results.addObject();
            row.put("menuKey", identity);
            row.put("menuName", source.path("newMenu").path("Name").asText());
            row.put("brand", source.path("newMenu").path("Brand").asText());
            row.put("status", document.path("status").asText());
            row.put("attemptReport", portable(output.relativize(attempt.resolve("report.json"))));
            if (published != null && Files.isRegularFile(published.resolve("report.json"))) {
                row.put("publishedReport", portable(output.relativize(published.resolve("report.json"))));
            }
            if (document.has("error")) row.set("error", document.get("error"));
            if (document.has("waitingReason")) row.set("waitingReason", document.get("waitingReason"));
            row.put("apiCallsAttempted", metrics.path("apiCallsAttempted").asInt());
            apiCalls += metrics.path("apiCallsAttempted").asInt();
            Files.writeString(runDirectory.resolve("results.jsonl"), JSON.writeValueAsString(row) + "\n",
                    StandardCharsets.UTF_8, StandardOpenOption.CREATE, StandardOpenOption.APPEND);
            System.out.println(row.path("status").asText() + " " + identity);
            if (document.has("error")) System.out.println("  " + document.path("error").asText());
        }
        summary.put("finishedAt", now());
        summary.put("menuCount", results.size());
        summary.put("apiCallsAttempted", apiCalls);
        ObjectNode counts = summary.putObject("counts");
        for (String status : Set.of("prepared", "success", "skipped", "failed", "needs_review", "waiting_for_data")) {
            int count = 0;
            for (JsonNode row : results) if (status.equals(row.path("status").asText())) count++;
            counts.put(status, count);
        }
        writeJson(runDirectory.resolve("summary.json"), summary);
        if (!dryRun) updateIndex(output.resolve("index.json"), summary);
        System.out.println("Results: " + runDirectory.resolve("summary.json"));
        System.out.println("Counts: " + counts + "; OpenAI API calls: " + apiCalls);
        return summary;
    }

    private static final class WaitingForData extends Exception {
        WaitingForData(String fields) { super(fields); }
    }

    private static void updateIndex(Path path, ObjectNode summary) throws IOException {
        ObjectNode index = summary.deepCopy();
        var combined = JSON.createArrayNode();
        var updated = new HashSet<String>();
        for (JsonNode row : summary.path("results")) updated.add(row.path("menuKey").asText());
        if (Files.isRegularFile(path)) {
            JsonNode previous = JSON.readTree(Files.readString(path, StandardCharsets.UTF_8));
            for (JsonNode row : previous.path("results")) {
                if (!updated.contains(row.path("menuKey").asText())) combined.add(row);
            }
        }
        combined.addAll((com.fasterxml.jackson.databind.node.ArrayNode) summary.path("results"));
        index.set("results", combined);
        index.put("menuCount", combined.size());
        index.set("lastRun", summary.deepCopy());
        ObjectNode counts = index.putObject("counts");
        for (String status : Set.of("prepared", "success", "skipped", "failed", "needs_review", "waiting_for_data")) {
            int count = 0;
            for (JsonNode row : combined) if (status.equals(row.path("status").asText())) count++;
            counts.put(status, count);
        }
        writeJson(path, index);
    }

    static String fingerprint(JsonNode data, String prompt, String imageHash) {
        return sha256(("report-v2|gpt-4o|temperature=0.3|max=1600|detail=high\n" + data + "\n" + prompt + "\n" + imageHash)
                .getBytes(StandardCharsets.UTF_8));
    }

    private static boolean cached(Path directory, String fingerprint) {
        try {
            JsonNode saved = JSON.readTree(Files.readString(directory.resolve("report.json"), StandardCharsets.UTF_8));
            return "success".equals(saved.path("status").asText()) && fingerprint.equals(saved.path("inputFingerprint").asText())
                    && ReportDocument.SECTIONS.values().stream().allMatch(key -> !saved.path(key).asText("").isBlank())
                    && Files.isRegularFile(directory.resolve("report.txt"));
        } catch (IOException e) { return false; }
    }

    static String sha256(byte[] bytes) {
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(bytes)); }
        catch (java.security.NoSuchAlgorithmException e) { throw new IllegalStateException(e); }
    }
    private static String now() { return OffsetDateTime.now(ZoneId.of("Asia/Seoul")).toString(); }
    private static String portable(Path path) { return path.toString().replace('\\', '/'); }
    private static void writeJson(Path path, JsonNode value) throws IOException {
        Files.writeString(path, JSON.writerWithDefaultPrettyPrinter().writeValueAsString(value), StandardCharsets.UTF_8);
    }
}
