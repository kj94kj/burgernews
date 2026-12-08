package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.util.Base64;

import static org.junit.jupiter.api.Assertions.*;

class MainTest {
    @Test
    void requestContainsSeparateImageContentWithExactEncodedBytes() throws Exception {
        // Serialization test only: no image download or API request is made by this test.
        var json = new ObjectMapper();
        try (var source = getClass().getResourceAsStream("/burgerking-collected-source.json")) {
            var data = ReportData.from(json.readTree(source));
            byte[] serializationProbe = data.toString().getBytes(StandardCharsets.UTF_8);
            var imageAsset = new ReportClient.ImageAsset(serializationProbe, "image/png", BatchGenerator.sha256(serializationProbe), 1, 1);
            var request = OpenAiReportClient.buildRequest("system prompt", data, imageAsset);
            assertEquals("gpt-4o", request.path("model").asText());
            assertFalse(request.path("store").asBoolean());
            assertEquals("system prompt", request.path("messages").get(0).path("content").asText());
            var content = request.path("messages").get(1).path("content");
            assertEquals(2, content.size());
            assertEquals("text", content.get(0).path("type").asText());
            assertTrue(content.get(0).path("text").asText().contains("priceChangePercent"));
            assertEquals("image_url", content.get(1).path("type").asText());
            var image = content.get(1).path("image_url");
            assertEquals("high", image.path("detail").asText());
            String url = image.path("url").asText();
            assertTrue(url.startsWith("data:image/png;base64,"));
            assertArrayEquals(serializationProbe, Base64.getDecoder().decode(url.substring(url.indexOf(',') + 1)));
        }
    }
}
