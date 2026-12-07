package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MenuProcessorTest {
    @Test
    void normalizesAndMergesRepeatedProducts() {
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

    @Test
    void mergesDifferentCodesAndSetsWithoutLosingDatesOrNewTags() {
        List<RawMenuItem> raw = List.of(
                new RawMenuItem("7710002", "한정후추버거 라지세트", "https://img/2026/12/04/set.png", true),
                new RawMenuItem("1100001", "한정 후추 버거", "https://img/2026/12/01/single.png", false),
                new RawMenuItem("7710001", "한정후추버거 세트", "https://img/no-date.png", false),
                new RawMenuItem("1100002", "한정 후추 버거 (L)", "https://img/2026/12/01/large.png", false),
                new RawMenuItem("1100003", "더블 한정후추버거", "https://img/2026/12/01/double.png", false));

        List<MenuItem> result = new MenuProcessor().process(raw, LocalDate.of(2026, 12, 8));
        assertEquals(2, result.size());
        MenuItem merged = result.get(0);
        assertEquals("1100001", merged.menuCode());
        assertEquals("한정 후추 버거", merged.menuName());
        assertEquals(LocalDate.of(2026, 12, 4), merged.imageDate());
        assertEquals("https://img/2026/12/04/set.png", merged.imageUrl());
        assertTrue(merged.newTag());
        assertEquals(MenuClassification.NEW, merged.classification());
        List<RawMenuItem> reversed = new ArrayList<>(raw);
        Collections.reverse(reversed);
        List<MenuItem> again = new MenuProcessor().process(reversed, LocalDate.of(2026, 12, 8));
        assertEquals(merged, again.stream().filter(menu -> menu.menuCode().equals("1100001")).findFirst().orElseThrow());
    }

    @Test
    void excludesLargeVariantsBeforeTheyCanAffectMetadataOrCreateStandaloneMenus() {
        List<RawMenuItem> raw = List.of(
                new RawMenuItem("1", "음료(R)", "https://img/2025/01/01/regular.png", false),
                new RawMenuItem("2", "음료(L)", "https://img/2026/12/08/large.png", true),
                new RawMenuItem("3", "별도 메뉴 （ ｌ ） 세트", "https://img/2026/12/08/only-large.png", true));
        List<MenuItem> result = new MenuProcessor().process(raw, LocalDate.of(2026, 12, 8));
        assertEquals(1, result.size());
        assertEquals("음료(R)", result.get(0).menuName());
        assertEquals(LocalDate.of(2025, 1, 1), result.get(0).imageDate());
        assertEquals(false, result.get(0).newTag());
    }
}
