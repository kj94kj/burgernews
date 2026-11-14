package kr.co.burgernews.mcdonalds;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.logging.Logger;

/** Java 17 표준 HttpClient만 사용해 공개 메뉴 API를 호출한다. */
public final class McDonaldsApiClient implements MenuPageFetcher {
    public static final URI API_URI = URI.create(
            "https://www.mcdonalds.co.kr/api/v1/kor/product/product/list");
    private static final Logger LOGGER = Logger.getLogger(McDonaldsApiClient.class.getName());
    private static final int MAX_ATTEMPTS = 3;

    private final HttpClient httpClient;
    private final MenuJsonParser parser;

    public McDonaldsApiClient() {
        this(HttpClient.newBuilder()
                .connectTimeout(Duration.ofSeconds(10))
                .followRedirects(HttpClient.Redirect.NORMAL)
                .build(), new MenuJsonParser());
    }

    McDonaldsApiClient(HttpClient httpClient, MenuJsonParser parser) {
        this.httpClient = httpClient;
        this.parser = parser;
    }

    @Override
    public MenuPage fetchPage(int page, int viewRows) throws IOException, InterruptedException {
        URI uri = URI.create(API_URI + "?page=" + page
                + "&view_rows=" + viewRows
                + "&mainCategory=1&subCategory=16&searchWord=");
        HttpRequest request = HttpRequest.newBuilder(uri)
                .timeout(Duration.ofSeconds(20))
                .header("Accept", "application/json")
                .header("User-Agent", "BurgerNews-MenuCollector/1.0")
                .GET()
                .build();

        IOException lastFailure = null;
        for (int attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
            HttpResponse<String> response;
            try {
                response = httpClient.send(
                        request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8));
            } catch (IOException e) {
                lastFailure = e;
                waitBeforeRetry(attempt, lastFailure);
                continue;
            }

            if (response.statusCode() == 200) {
                return parser.parse(response.body());
            }
            lastFailure = new IOException("HTTP " + response.statusCode() + " (page=" + page + ")");
            if (response.statusCode() < 500 && response.statusCode() != 429) {
                throw lastFailure;
            }
            waitBeforeRetry(attempt, lastFailure);
        }
        throw lastFailure == null ? new IOException("알 수 없는 API 호출 오류") : lastFailure;
    }

    private static void waitBeforeRetry(int attempt, IOException failure) throws InterruptedException {
        if (attempt >= MAX_ATTEMPTS) {
            return;
        }
        long backoffMillis = 1_000L * attempt;
        LOGGER.warning("API 호출 실패, " + backoffMillis + "ms 후 재시도 "
                + attempt + "/" + MAX_ATTEMPTS + ": " + failure.getMessage());
        Thread.sleep(backoffMillis);
    }
}
