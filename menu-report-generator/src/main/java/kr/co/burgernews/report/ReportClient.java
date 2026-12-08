package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

/** Injectable boundary: offline tests never construct HTTP clients or load credentials. */
interface ReportClient {
    ImageAsset image(String brand, String collectedUrl) throws Exception;
    Generation generate(ObjectNode data, String prompt, ImageAsset image) throws Exception;

    record ImageAsset(byte[] bytes, String mimeType, String sha256, int width, int height) {}
    record Generation(String text, ObjectNode metrics, JsonNode response) {}
}
