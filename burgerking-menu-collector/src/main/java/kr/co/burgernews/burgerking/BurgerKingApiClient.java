package kr.co.burgernews.burgerking;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public final class BurgerKingApiClient {
    public static final URI DEFAULT_ENDPOINT =
            URI.create("https://www.burgerking.co.kr/burgerking/BKR0632.json");

    private final HttpClient httpClient;
    private final ObjectMapper objectMapper;
    private final URI endpoint;

    public BurgerKingApiClient(URI endpoint) {
        this(HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(10))
                .followRedirects(HttpClient.Redirect.NORMAL)
                .build(), new ObjectMapper(), endpoint);
    }

    BurgerKingApiClient(HttpClient httpClient, ObjectMapper objectMapper, URI endpoint) {
        this.httpClient = httpClient;
        this.objectMapper = objectMapper;
        this.endpoint = endpoint;
    }

    public String fetchMenuJson() throws MenuCollectionException {
        HttpRequest request = HttpRequest.newBuilder(endpoint)
                .timeout(Duration.ofSeconds(30))
                .header("Accept", "application/json")
                .header("Accept-Language", "ko-KR")
                .header("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                .header("Referer", "https://www.burgerking.co.kr/menu/main")
                .header("User-Agent", "burgerking-menu-collector/1.0")
                .POST(HttpRequest.BodyPublishers.ofString(createRequestBody()))
                .build();

        try {
            HttpResponse<String> response = httpClient.send(
                    request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
            if (response.statusCode() < 200 || response.statusCode() >= 300) {
                throw new MenuCollectionException(
                        "버거킹 메뉴 요청 실패: HTTP " + response.statusCode() + " (" + endpoint + ")");
            }
            if (response.body() == null || response.body().isBlank()) {
                throw new MenuCollectionException("버거킹 메뉴 응답이 비어 있습니다.");
            }
            return response.body();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new MenuCollectionException("버거킹 메뉴 요청 중 작업이 중단되었습니다.", e);
        } catch (IOException e) {
            throw new MenuCollectionException("버거킹 메뉴 요청 중 네트워크 오류가 발생했습니다.", e);
        }
    }

    private String createRequestBody() throws MenuCollectionException {
        Map<String, Object> header = new LinkedHashMap<>();
        header.put("result", true);
        header.put("error_code", "");
        header.put("error_text", "");
        header.put("info_text", "");
        header.put("message_version", "");
        header.put("login_session_id", "");
        header.put("trcode", endpointCode());

        Map<String, Object> message = new LinkedHashMap<>();
        message.put("header", header);
        message.put("body", Map.of("menuKeywordList", List.of()));

        try {
            String json = objectMapper.writeValueAsString(message);
            return "message=" + URLEncoder.encode(json, StandardCharsets.UTF_8);
        } catch (JsonProcessingException e) {
            throw new MenuCollectionException("버거킹 요청 데이터를 만들 수 없습니다.", e);
        }
    }

    private String endpointCode() {
        String path = endpoint.getPath();
        int slash = path.lastIndexOf('/');
        String fileName = slash >= 0 ? path.substring(slash + 1) : path;
        return fileName.endsWith(".json")
                ? fileName.substring(0, fileName.length() - ".json".length())
                : fileName;
    }
}
