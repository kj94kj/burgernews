package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MenuProcessorTest {
    @Test
    void normalizesAndDeduplicatesByMenuCodeWhileKeepingFirstItem() {
        List<RawMenuItem> raw = List.of(
                new RawMenuItem("A001", "와퍼 세트", "https://img/2026/11/01/a.png", true),
                new RawMenuItem("A001", "와퍼 라지세트", "https://img/2020/01/01/b.png", false),
                new RawMenuItem("A002", "치즈와퍼", "https://img/no-date.png", false));

        List<MenuItem> result = new MenuProcessor().process(raw, LocalDate.of(2026, 11, 14));

        assertEquals(2, result.size());
        assertEquals("와퍼", result.get(0).menuName());
        assertEquals(MenuClassification.NEW, result.get(0).classification());
        assertTrue(result.get(0).newTag());
        assertEquals(MenuClassification.UNKNOWN_DATE, result.get(1).classification());
    }
}
