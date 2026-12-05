package kr.co.burgernews.lotteria;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;

public final class LotteriaHtmlClient implements MenuHtmlFetcher {
    public static final URI DEFAULT_ENDPOINT = URI.create("https://www.lotteeatz.com/brand/ria");

    private final HttpClient httpClient;
    private final URI endpoint;

    public LotteriaHtmlClient(URI endpoint) {
        this(HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(10))
                .followRedirects(HttpClient.Redirect.NORMAL)
                .build(), endpoint);
    }

    LotteriaHtmlClient(HttpClient httpClient, URI endpoint) {
        this.httpClient = httpClient;
        this.endpoint = endpoint;
    }

    @Override
    public String fetchMenuHtml() throws MenuCollectionException {
        HttpRequest request = HttpRequest.newBuilder(endpoint)
                .timeout(Duration.ofSeconds(30))
                .header("Accept", "text/html")
                .header("Accept-Language", "ko-KR")
                .header("User-Agent", "lotteria-menu-collector/1.0")
                .GET()
                .build();

        try {
            HttpResponse<String> response = httpClient.send(
                    request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
            if (response.statusCode() < 200 || response.statusCode() >= 300) {
                throw new MenuCollectionException(
                        "롯데리아 메뉴 요청 실패: HTTP " + response.statusCode() + " (" + endpoint + ")");
            }
            if (response.body() == null || response.body().isBlank()) {
                throw new MenuCollectionException("롯데리아 메뉴 HTML 응답이 비어 있습니다.");
            }
            return response.body();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new MenuCollectionException("롯데리아 메뉴 요청 중 작업이 중단되었습니다.", e);
        } catch (IOException e) {
            throw new MenuCollectionException("롯데리아 메뉴 요청 중 네트워크 오류가 발생했습니다.", e);
        }
    }
}
