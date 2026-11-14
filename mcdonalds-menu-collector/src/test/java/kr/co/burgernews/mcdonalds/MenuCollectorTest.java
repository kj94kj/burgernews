package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.RawMenuItem;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.assertEquals;

class MenuCollectorTest {
    @Test
    void repeatsPagesAndRemovesDuplicateIds() throws Exception {
        AtomicInteger calls = new AtomicInteger();
        MenuPageFetcher fetcher = (page, rows) -> {
            calls.incrementAndGet();
            if (page == 1) {
                return new MenuPage(7, List.of(
                        item("1"), item("2"), item("3"), item("4"), item("5"), item("6")));
            }
            return new MenuPage(7, List.of(item("6"), item("7")));
        };

        List<RawMenuItem> result = new MenuCollector(fetcher, 0).collectAll();

        assertEquals(2, calls.get());
        assertEquals(List.of("1", "2", "3", "4", "5", "6", "7"),
                result.stream().map(RawMenuItem::id).toList());
    }

    @Test
    void fallsBackToShortPageWhenTotalCountIsAbsent() throws Exception {
        AtomicInteger calls = new AtomicInteger();
        MenuPageFetcher fetcher = (page, rows) -> {
            calls.incrementAndGet();
            return page == 1
                    ? new MenuPage(null, List.of(item("1"), item("2"), item("3"),
                            item("4"), item("5"), item("6")))
                    : new MenuPage(null, List.of(item("7")));
        };

        assertEquals(7, new MenuCollector(fetcher, 0).collectAll().size());
        assertEquals(2, calls.get());
    }

    private static RawMenuItem item(String id) {
        return new RawMenuItem(id, "메뉴 " + id, "", "");
    }
}
