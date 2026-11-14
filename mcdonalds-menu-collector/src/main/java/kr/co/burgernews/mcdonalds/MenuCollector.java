package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.RawMenuItem;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.logging.Logger;

/** totalCount를 우선 사용하고, 없으면 빈 페이지/짧은 페이지로 종료한다. */
public final class MenuCollector {
    public static final int VIEW_ROWS = 6;
    private static final int MAX_PAGES = 100;
    private static final Logger LOGGER = Logger.getLogger(MenuCollector.class.getName());

    private final MenuPageFetcher pageFetcher;
    private final long pageDelayMillis;

    public MenuCollector(MenuPageFetcher pageFetcher, long pageDelayMillis) {
        if (pageDelayMillis < 0) {
            throw new IllegalArgumentException("pageDelayMillis는 0 이상이어야 합니다.");
        }
        this.pageFetcher = pageFetcher;
        this.pageDelayMillis = pageDelayMillis;
    }

    public List<RawMenuItem> collectAll() throws IOException, InterruptedException {
        Map<String, RawMenuItem> uniqueById = new LinkedHashMap<>();
        Integer expectedTotal = null;
        boolean finished = false;

        for (int page = 1; page <= MAX_PAGES; page++) {
            LOGGER.info("메뉴 API 조회: page=" + page + ", view_rows=" + VIEW_ROWS);
            MenuPage response = pageFetcher.fetchPage(page, VIEW_ROWS);

            if (response.totalCount() != null) {
                if (expectedTotal != null && !expectedTotal.equals(response.totalCount())) {
                    throw new MenuDataException("페이지 조회 중 totalCount가 변경되었습니다: "
                            + expectedTotal + " -> " + response.totalCount());
                }
                expectedTotal = response.totalCount();
            }

            for (RawMenuItem item : response.items()) {
                RawMenuItem previous = uniqueById.putIfAbsent(item.id(), item);
                if (previous != null) {
                    LOGGER.warning("중복 메뉴 ID를 제외했습니다: " + item.id());
                }
            }

            boolean emptyPage = response.items().isEmpty();
            boolean shortPage = response.items().size() < VIEW_ROWS;
            boolean reachedTotal = expectedTotal != null && uniqueById.size() >= expectedTotal;
            if (emptyPage || shortPage || reachedTotal) {
                finished = true;
                break;
            }
            if (pageDelayMillis > 0) {
                Thread.sleep(pageDelayMillis);
            }
        }

        if (!finished) {
            throw new MenuDataException("안전 제한(" + MAX_PAGES + "페이지)에 도달했습니다.");
        }
        if (expectedTotal != null && uniqueById.size() < expectedTotal) {
            LOGGER.warning("API totalCount=" + expectedTotal + "이지만 고유 메뉴 "
                    + uniqueById.size() + "개를 수집했습니다.");
        }
        return List.copyOf(uniqueById.values());
    }
}
