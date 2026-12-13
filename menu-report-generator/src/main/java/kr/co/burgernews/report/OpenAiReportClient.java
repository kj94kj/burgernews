package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import javax.imageio.ImageIO;
import javax.imageio.stream.MemoryCacheImageInputStream;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Base64;
import java.util.Map;
import java.util.Set;

final class OpenAiReportClient implements ReportClient {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final URI ENDPOINT = URI.create("https://api.openai.com/v1/chat/completions");
    private final Path envPath;
    private HttpClient http;

    OpenAiReportClient(Path project) { envPath = project.resolve(".env"); }

    private HttpClient http() {
        if (http == null) http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(20))
                .followRedirects(HttpClient.Redirect.NEVER).build();
        return http;
    }

    static URI officialImageUri(String brand, String url) {
        URI uri = URI.create(url);
        Map<String, Set<String>> hosts = Map.of(
                "BurgerKing", Set.of("mob-prd.burgerking.co.kr"),
                "McDonalds", Set.of("www.mcdonalds.co.kr", "mcdonalds.co.kr"),
                "Lotteria", Set.of("img.lotteeatz.com"));
        String prefix = "BurgerKing".equals(brand) ? "/images/menu/" : "/upload/";
        if (!"https".equals(uri.getScheme()) || !hosts.getOrDefault(brand, Set.of()).contains(uri.getHost())
                || uri.getUserInfo() != null || (uri.getPort() != -1 && uri.getPort() != 443)
                || !uri.getPath().startsWith(prefix)) {
            throw new IllegalArgumentException("Expected a collected official menu image URL for " + brand + ".");
        }
        return uri;
    }

    @Override public ImageAsset image(String brand, String url) throws Exception {
        var request = HttpRequest.newBuilder(officialImageUri(brand, url)).timeout(Duration.ofSeconds(40))
                .header("Accept", "image/png,image/jpeg,image/gif").GET().build();
        var response = http().send(request, HttpResponse.BodyHandlers.ofByteArray());
        byte[] bytes = response.body();
        if (response.statusCode() != 200 || bytes.length == 0 || bytes.length > 20 * 1024 * 1024) {
            throw new IOException("Official image download failed: HTTP " + response.statusCode() + ".");
        }
        try (var stream = new MemoryCacheImageInputStream(new ByteArrayInputStream(bytes))) {
            var readers = ImageIO.getImageReaders(stream);
            if (!readers.hasNext()) throw new IOException("Official image is not a decodable PNG/JPEG/GIF.");
            var reader = readers.next();
            try {
                reader.setInput(stream);
                String mime = switch (reader.getFormatName().toLowerCase(java.util.Locale.ROOT)) {
                    case "png" -> "image/png";
                    case "jpg", "jpeg" -> "image/jpeg";
                    case "gif" -> "image/gif";
                    default -> throw new IOException("Unsupported official image format.");
                };
                var decoded = reader.read(0);
                return new ImageAsset(bytes, mime, BatchGenerator.sha256(bytes), decoded.getWidth(), decoded.getHeight());
            } finally { reader.dispose(); }
        }
    }

    @Override public Generation generate(ObjectNode data, String prompt, ImageAsset image) throws Exception {
        String key = DotEnv.readKey(envPath);
        HttpRequest request = HttpRequest.newBuilder(ENDPOINT).timeout(Duration.ofSeconds(120))
                .header("Authorization", "Bearer " + key).header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(buildRequest(prompt, data, image)), StandardCharsets.UTF_8)).build();
        HttpClient client = http();
        long start = System.nanoTime();
        HttpResponse<String> response;
        try {
            // One send only; no automatic retries or repair calls.
            response = client.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
        } catch (IOException | InterruptedException e) {
            if (e instanceof InterruptedException) Thread.currentThread().interrupt();
            throw new ApiFailure(e.getClass().getSimpleName(), Duration.ofNanos(System.nanoTime() - start).toMillis());
        }
        ObjectNode metrics = JSON.createObjectNode();
        metrics.put("apiCallsAttempted", 1);
        metrics.put("httpStatus", response.statusCode());
        metrics.put("responseTimeMs", Duration.ofNanos(System.nanoTime() - start).toMillis());
        metrics.put("requestedModel", "gpt-4o");
        metrics.put("requestId", response.headers().firstValue("x-request-id").orElse(""));
        metrics.put("imageCount", image == null ? 0 : 1);
        metrics.put("inputTokensIncludeImage", image != null);
        String body = response.body().replace(key, "[REDACTED]");
        com.fasterxml.jackson.databind.JsonNode result;
        try { result = JSON.readTree(body); }
        catch (IOException e) {
            metrics.put("complete", false);
            metrics.put("error", "OpenAI returned invalid JSON.");
            return new Generation("", metrics, JSON.createObjectNode().put("error", "Invalid JSON response."));
        }
        if (result == null) result = JSON.createObjectNode();
        var choice = result.path("choices").path(0);
        String text = choice.path("message").path("content").asText("");
        metrics.put("complete", response.statusCode() == 200 && "stop".equals(choice.path("finish_reason").asText())
                && !text.isBlank() && choice.path("message").path("refusal").asText("").isBlank());
        metrics.put("responseModel", result.path("model").asText(""));
        metrics.put("finishReason", choice.path("finish_reason").asText(""));
        metrics.set("usage", result.has("usage") ? result.get("usage") : JSON.nullNode());
        if (response.statusCode() != 200) {
            metrics.put("error", errorDescription(response.statusCode(), result));
        }
        return new Generation(text, metrics, result);
    }

    static String errorDescription(int status, com.fasterxml.jackson.databind.JsonNode result) {
        String code = result.path("error").path("code").asText("");
        if (!code.matches("[a-z0-9_]{1,80}")) code = "";
        String detail = "expired_secret_key".equals(code)
                ? " API key has expired. Replace OPENAI_API_KEY (environment variable takes precedence over .env)."
                : status == 401 ? " Authentication failed. Check OPENAI_API_KEY." : "";
        // Do not echo the server's message: invalid-key responses may contain key fragments.
        return "OpenAI HTTP " + status + (code.isEmpty() ? "" : " (" + code + ")")
                + "." + detail + " No retry performed.";
    }

    static ObjectNode buildRequest(String prompt, ObjectNode data, ImageAsset image) throws IOException {
        ObjectNode request = JSON.createObjectNode();
        request.put("model", "gpt-4o");
        request.put("temperature", 0.3);
        request.put("max_completion_tokens", 1600);
        request.put("store", false);
        var messages = request.putArray("messages");
        messages.addObject().put("role", "system").put("content", prompt);
        var content = messages.addObject().put("role", "user").putArray("content");
        content.addObject().put("type", "text").put("text",
                "다음은 실제 수집 데이터와 Java 계산 결과입니다. null은 누락값이므로 추정하거나 예시의 값으로 채우지 마세요. "
                        + "메뉴 특징, 가격 비교, 중량 비교, 가성비 분석, 종합 평가를 각각 **소제목**과 본문으로 작성하세요. "
                        + "가격 비교 주의사항은 저장용 메타데이터이므로 보고서 본문에는 반복하지 마세요.\n"
                        + JSON.writerWithDefaultPrettyPrinter().writeValueAsString(data));
        if (image != null) content.addObject().put("type", "image_url").putObject("image_url")
                .put("url", "data:" + image.mimeType() + ";base64," + Base64.getEncoder().encodeToString(image.bytes()))
                .put("detail", "high");
        return request;
    }

    static final class ApiFailure extends IOException {
        final long elapsedMs;
        ApiFailure(String type, long elapsedMs) {
            super("OpenAI transport failure (" + type + "). No retry performed.");
            this.elapsedMs = elapsedMs;
        }
    }
}
