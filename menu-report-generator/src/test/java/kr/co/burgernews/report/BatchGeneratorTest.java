package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import static org.junit.jupiter.api.Assertions.*;

class BatchGeneratorTest {
    private static final ObjectMapper JSON = new ObjectMapper();
    @TempDir Path output;

    private ArrayNode sources() throws Exception {
        try (var stream = getClass().getResourceAsStream("/collected-menu-sources.json")) {
            return (ArrayNode) JSON.readTree(stream);
        }
    }

    private String prompt() throws Exception {
        return "Offline test prompt; no network calls.";
    }

    private String report() throws Exception {
        try (var stream = getClass().getResourceAsStream("/report-example.txt")) {
            return new String(stream.readAllBytes(), StandardCharsets.UTF_8).strip();
        }
    }

    private ObjectNode source() throws Exception {
        for (JsonNode row : sources()) if ("해장와퍼".equals(row.path("newMenu").path("Key").asText())) return (ObjectNode) row;
        throw new IllegalStateException("Collected test source is missing.");
    }

    private final class FakeClient implements ReportClient {
        int imageCalls;
        int calls;
        boolean fail;
        String imageRevision = "original";
        String responseText;
        @Override public ImageAsset image(String brand, String url) {
            imageCalls++;
            byte[] probe = (url + imageRevision).getBytes(StandardCharsets.UTF_8);
            return new ImageAsset(probe, "image/png", BatchGenerator.sha256(probe), 1, 1);
        }
        @Override public Generation generate(ObjectNode data, String prompt, ImageAsset image) throws Exception {
            calls++;
            if (fail) throw new OpenAiReportClient.ApiFailure("offline simulated failure", 12);
            ObjectNode metrics = JSON.createObjectNode().put("apiCallsAttempted", 1).put("complete", true)
                    .put("responseModel", "offline-test-double");
            metrics.set("usage", JSON.createObjectNode().put("prompt_tokens", 10).put("completion_tokens", 20).put("total_tokens", 30));
            return new Generation(responseText == null ? report() : responseText, metrics,
                    JSON.createObjectNode().put("offlineTestDouble", true));
        }
    }

    @Test void dryRunPreparesAllEightActualMenusWithoutTouchingNetworkOrKey() throws Exception {
        FakeClient client = new FakeClient();
        var summary = new BatchGenerator(client).run(sources(), prompt(), output, true);
        assertEquals(8, summary.path("menuCount").asInt());
        assertEquals(6, summary.path("counts").path("prepared").asInt());
        assertEquals(2, summary.path("counts").path("waiting_for_data").asInt());
        assertEquals(0, client.calls);
        assertEquals(0, client.imageCalls);
        assertEquals(0, summary.path("apiCallsAttempted").asInt());
        assertFalse(Files.exists(output.resolve("index.json")));
        var brands = new HashSet<String>();
        for (JsonNode row : summary.path("results")) brands.add(row.path("brand").asText());
        assertEquals(java.util.Set.of("BurgerKing", "McDonalds", "Lotteria"), brands);
    }

    @Test void actualRepresentativeNamesAndMissingWeightsArePreserved() throws Exception {
        for (JsonNode source : sources()) {
            var data = ReportData.from(source);
            if ("McDonalds".equals(data.path("brand").asText())) {
                assertEquals("빅맥®", data.path("representative").path("name").asText());
                assertTrue(data.path("comparison").path("weightRatio").isNull());
                assertTrue(data.path("comparison").path("newPricePer100gWon").isNull());
                assertTrue(data.path("comparison").path("priceDifference").isNumber());
            }
            if ("Lotteria".equals(data.path("brand").asText())) {
                assertEquals("리아 불고기", data.path("representative").path("name").asText());
                assertTrue(data.path("comparison").path("sameSalesChannelConfirmed").asBoolean());
                assertFalse(data.path("limitations").toString().contains("공식 설명에 구체적인 재료"));
            }
        }
    }

    @Test void everyMissingPriceOrWeightWaitsWithoutImageOrModelCallsAndResumesWhenReady() throws Exception {
        for (String section : java.util.List.of("newMenu", "representative")) {
            for (String field : section.equals("newMenu") ? java.util.List.of("NewPrice", "NewWeightG")
                    : java.util.List.of("Price", "WeightG")) {
                ObjectNode incomplete = source();
                ((ObjectNode) incomplete.path(section)).put(field, "");
                FakeClient client = new FakeClient();
                var batch = new BatchGenerator(client);
                var pending = batch.run(JSON.createArrayNode().add(incomplete), prompt(), output, false);
                assertEquals(1, pending.path("counts").path("waiting_for_data").asInt(), section + "." + field);
                assertEquals(0, client.calls);
                assertEquals(0, client.imageCalls);
                var complete = batch.run(JSON.createArrayNode().add(source()), prompt(), output, false);
                assertEquals(1, complete.path("counts").path("success").asInt());
                assertEquals(1, client.calls);
                // Use a fresh directory on the next case so each resume is a real generation.
                output = Files.createTempDirectory(output, "next-");
            }
        }
    }

    @Test void partialBrandRunPreservesOtherBrandsInIndexAndPublishedFiles() throws Exception {
        FakeClient client = new FakeClient();
        var batch = new BatchGenerator(client);
        var all = batch.run(sources(), prompt(), output, false);
        var retained = new java.util.HashMap<Path, String>();
        for (JsonNode row : all.path("results")) {
            if (!"McDonalds".equals(row.path("brand").asText()) && row.has("publishedReport")) {
                Path file = output.resolve(row.path("publishedReport").asText());
                retained.put(file, Files.readString(file));
            }
        }
        var mcdonalds = JSON.createArrayNode();
        for (JsonNode row : sources()) {
            if (!"McDonalds".equals(row.path("newMenu").path("Brand").asText())) continue;
            ((ObjectNode) row.path("newMenu")).put("NewWeightG", "268");
            ((ObjectNode) row.path("representative")).put("WeightG", "223");
            mcdonalds.add(row);
        }
        var partial = batch.run(mcdonalds, prompt(), output, false);
        assertEquals(2, partial.path("counts").path("success").asInt());
        JsonNode index = JSON.readTree(Files.readString(output.resolve("index.json")));
        assertEquals(8, index.path("results").size());
        assertEquals(2, index.path("lastRun").path("apiCallsAttempted").asInt());
        for (var entry : retained.entrySet()) assertEquals(entry.getValue(), Files.readString(entry.getKey()));
    }

    @Test void successfulUnchangedReportsAreSkippedAndTimestampsDoNotInvalidate() throws Exception {
        FakeClient client = new FakeClient();
        var rows = JSON.createArrayNode().add(source());
        var batch = new BatchGenerator(client);
        var first = batch.run(rows, prompt(), output, false);
        assertEquals(1, first.path("counts").path("success").asInt());
        ((ObjectNode) rows.get(0).path("newMenu")).put("UpdatedAt", "different capture time");
        var second = batch.run(rows, prompt(), output, false);
        assertEquals(1, second.path("counts").path("skipped").asInt());
        assertEquals(1, client.calls);
        assertEquals(2, client.imageCalls); // Same-URL image replacement is still detected.
        assertEquals(0, second.path("apiCallsAttempted").asInt());
        var saved = JSON.readTree(Files.readString(output.resolve(first.path("results").get(0).path("publishedReport").asText())));
        assertEquals("success", saved.path("status").asText());
        assertEquals(4500, saved.path("comparison").path("priceDifference").asInt());
        assertEquals(11900, saved.path("newMenu").path("priceWon").asInt());
        assertEquals(10, saved.path("tokenUsage").path("prompt_tokens").asInt());
        assertFalse(saved.path("generatedAt").asText().isBlank());
        for (String field : ReportDocument.SECTIONS.values()) assertFalse(saved.path(field).asText().isBlank());
    }

    @Test void changedInputsPromptAndSameUrlImageBytesEachTriggerOneGeneration() throws Exception {
        FakeClient client = new FakeClient();
        var rows = JSON.createArrayNode().add(source());
        var batch = new BatchGenerator(client);
        String originalPrompt = prompt();
        batch.run(rows, originalPrompt, output, false);
        ((ObjectNode) rows.get(0).path("newMenu")).put("NewPrice", "10900");
        batch.run(rows, originalPrompt, output, false);
        ((ObjectNode) rows.get(0).path("newMenu")).put("NewWeightG", "338");
        batch.run(rows, originalPrompt, output, false);
        ((ObjectNode) rows.get(0).path("content")).put("description", "");
        batch.run(rows, originalPrompt, output, false);
        batch.run(rows, originalPrompt + "\n", output, false);
        client.imageRevision = "replaced bytes";
        batch.run(rows, originalPrompt + "\n", output, false);
        ((ObjectNode) rows.get(0).path("content")).put("imageUrl", sources().get(0).path("content").path("imageUrl").asText());
        batch.run(rows, originalPrompt + "\n", output, false);
        assertEquals(7, client.calls);
    }

    @Test void oneFailureDoesNotStopOthersAndNeverRetriesOrDestroysPreviousSuccess() throws Exception {
        FakeClient client = new FakeClient();
        var batch = new BatchGenerator(client);
        var rows = JSON.createArrayNode().add(source());
        var first = batch.run(rows, prompt(), output, false);
        Path published = output.resolve(first.path("results").get(0).path("publishedReport").asText());
        String original = Files.readString(published);
        client.fail = true;
        var bad = batch.run(rows, prompt() + "changed", output, false);
        assertEquals(1, bad.path("counts").path("failed").asInt());
        assertEquals(2, client.calls);
        assertEquals(original, Files.readString(published));
        client.fail = false;
        ObjectNode corrupt = source();
        ((ObjectNode) corrupt.path("newMenu")).put("NewWeightG", "0");
        ObjectNode another = (ObjectNode) sources().get(0);
        var mixed = batch.run(JSON.createArrayNode().add(corrupt).add(another), prompt(), output, false);
        assertEquals(1, mixed.path("counts").path("failed").asInt());
        assertEquals(1, mixed.path("counts").path("success").asInt());
        assertEquals(3, client.calls);
    }

    @Test void missingImageUsesAvailableDataButBadDownloadDoesNotSilentlyOmitExistingImage() throws Exception {
        FakeClient client = new FakeClient();
        ObjectNode missing = source();
        ((ObjectNode) missing.path("content")).put("imageUrl", "");
        var result = new BatchGenerator(client).run(JSON.createArrayNode().add(missing), prompt(), output, false);
        assertEquals(1, result.path("counts").path("success").asInt());
        assertEquals(0, client.imageCalls);
        assertEquals(1, client.calls);
        ReportClient failedDownload = new ReportClient() {
            public ImageAsset image(String brand, String url) throws Exception { throw new java.io.IOException("simulated image failure"); }
            public Generation generate(ObjectNode data, String prompt, ImageAsset image) { fail("API must not be called"); return null; }
        };
        var failure = new BatchGenerator(failedDownload).run(JSON.createArrayNode().add(source()), prompt(), output, false);
        assertEquals(1, failure.path("counts").path("failed").asInt());
        assertEquals(0, failure.path("apiCallsAttempted").asInt());
    }

    @Test void malformedReportNeedsReviewAndIsNotCachedOrAutomaticallyRegenerated() throws Exception {
        FakeClient client = new FakeClient();
        client.responseText = "No structured sections in this simulated response.";
        var summary = new BatchGenerator(client).run(JSON.createArrayNode().add(source()), prompt(), output, false);
        assertEquals(1, summary.path("counts").path("needs_review").asInt());
        assertEquals(1, client.calls);
        assertFalse(summary.path("results").get(0).has("publishedReport"));
    }

    @Test void llmNumbersNeverReplaceJavaValuesAndDuplicateSectionsAreRejected() throws Exception {
        var document = ReportDocument.create(ReportData.from(source()));
        assertTrue(ReportDocument.applyText(document, report().replace("11,900", "999,999")));
        assertEquals(11900, document.path("newMenu").path("priceWon").asInt());
        assertEquals(4500, document.path("comparison").path("priceDifference").asInt());
        assertFalse(ReportDocument.applyText(document, report() + "\n**가격 비교**\n반복"));
    }

    @Test void excludesRepresentativesAndDuplicatesFromProcessing() throws Exception {
        ObjectNode representative = source();
        ((ObjectNode) representative.path("content")).put("Role", "Representative");
        assertThrows(IllegalArgumentException.class, () -> ReportData.from(representative));
        FakeClient client = new FakeClient();
        var summary = new BatchGenerator(client).run(JSON.createArrayNode().add(source()).add(source()), prompt(), output, false);
        assertEquals(1, summary.path("menuCount").asInt());
        assertEquals(1, client.calls);
    }

    @Test void validatesThreeOfficialImageDomainsAndMissingImageRequest() throws Exception {
        for (JsonNode source : sources()) {
            var data = ReportData.from(source);
            assertNotNull(OpenAiReportClient.officialImageUri(data.path("brand").asText(), data.path("newMenu").path("officialImageUrl").asText()));
        }
        assertThrows(IllegalArgumentException.class, () -> OpenAiReportClient.officialImageUri("BurgerKing", "https://example.com/image.png"));
        var request = OpenAiReportClient.buildRequest(prompt(), ReportData.from(source()), null);
        assertEquals(1, request.path("messages").get(1).path("content").size());
        assertEquals("gpt-4o", request.path("model").asText());
    }
}
