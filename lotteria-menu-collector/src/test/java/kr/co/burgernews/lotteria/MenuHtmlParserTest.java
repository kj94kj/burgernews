package kr.co.burgernews.lotteria;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.net.URI;
import java.util.List;
import org.junit.jupiter.api.Test;

class MenuHtmlParserTest {
    private static final URI PAGE = URI.create("https://www.lotteeatz.com/brand/ria");
    private final MenuHtmlParser parser = new MenuHtmlParser();

    @Test
    void readsOnlyBurgerSectionDeduplicatesByIdAndUsesExactNewBadge() throws Exception {
        String html = """
                <section class="mn-section"><h2 class="mn-section-title">추천메뉴</h2>
                  %s
                  %s
                </section>
                <section class="mn-section"><h2 class="mn-section-title">버거</h2>
                  %s
                  %s
                  %s
                  %s
                  %s
                </section>
                <section class="mn-section"><h2 class="mn-section-title">디저트</h2>
                  %s
                </section>
                """.formatted(
                card("REP_1", "추천 신상품", "NEW", "/upload/2026/12/01/a.png"),
                card("REP_2", "버거 중복", "BEST", "/upload/2026/11/01/b.png"),
                card("REP_2", "버거 중복", "BEST", "/upload/2026/11/01/b.png"),
                card("REP_2", "버거 중복", "NEW", "/upload/2026/12/02/b.png"),
                card("REP_3", "새 버거", "NEW", "/upload/2020/01/01/c.png"),
                card("REP_4", "이미지 교체 상품", "BEST", "/upload/2026/12/06/d.png"),
                card("REP_5", "배지 비슷한 상품", "NEW 메뉴", "/upload/2026/12/06/e.png"),
                card("REP_6", "디저트", "NEW", "/upload/2026/12/06/f.png"));

        List<MenuItem> menus = parser.parse(html, PAGE);
        assertEquals(4, menus.size());
        assertEquals("REP_2", menus.get(0).menuCode());
        assertTrue(menus.get(0).newTag());
        assertEquals("7,900원", menus.get(0).price());
        assertEquals("https://www.lotteeatz.com/upload/2026/11/01/b.png", menus.get(0).imageUrl());
        assertTrue(menus.get(1).newTag());
        assertFalse(menus.get(2).newTag());
        assertFalse(menus.get(3).newTag());
    }

    @Test
    void validBurgerCardsWithNoNewBadgeAreSuccessful() throws Exception {
        String html = burgerSection(card("REP_1", "기존 버거", "BEST", "/a.png"));
        List<MenuItem> menus = parser.parse(html, PAGE);
        assertEquals(1, menus.size());
        assertEquals(0, menus.stream().filter(MenuItem::newTag).count());
    }

    @Test
    void missingBurgerSectionOrCardsAreCollectionFailures() {
        assertThrows(MenuCollectionException.class,
                () -> parser.parse("<section class='mn-section'><h2 class='mn-section-title'>디저트</h2></section>", PAGE));
        assertThrows(MenuCollectionException.class,
                () -> parser.parse(burgerSection(""), PAGE));
        assertThrows(MenuCollectionException.class,
                () -> parser.parse("", PAGE));
    }

    @Test
    void missingRequiredProductFieldIsCollectionFailure() {
        String html = burgerSection("""
                <div class="mn-card"><div class="mn-card-body" id="REP_1">
                  <p class="mn-card-name">상품</p><span class="mn-card-price">7,900원</span>
                </div></div>
                """);
        assertThrows(MenuCollectionException.class, () -> parser.parse(html, PAGE));
    }

    private static String burgerSection(String cards) {
        return "<section class='mn-section'><h2 class='mn-section-title'>버거</h2>"
                + cards + "</section>";
    }

    private static String card(String id, String name, String badge, String image) {
        return """
                <div class="mn-card">
                  <img class="mn-card-img" src="%s">
                  <div class="mn-card-body" id="%s">
                    <span class="mn-badge">%s</span>
                    <p class="mn-card-name">%s</p>
                    <span class="mn-card-price">7,900원</span>
                  </div>
                </div>
                """.formatted(image, id, badge, name);
    }
}
