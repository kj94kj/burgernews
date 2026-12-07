package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;

class MenuNameNormalizerTest {
    private final MenuNameNormalizer normalizer = new MenuNameNormalizer();

    @Test
    void removesSetSuffixOnlyAtEnd() {
        assertEquals("통새우와퍼", normalizer.normalize("통새우와퍼 세트"));
        assertEquals("통새우와퍼", normalizer.normalize("통새우와퍼 라지세트"));
        assertEquals("세트메뉴 와퍼", normalizer.normalize("세트메뉴 와퍼"));
    }

    @Test
    void ignoresWhitespaceForIdentityButPreservesSizesAndVariants() {
        assertEquals(normalizer.key("해장 와퍼"), normalizer.key("해장와퍼 라지세트"));
        assertEquals("해장와퍼", normalizer.key("해장\u00a0와퍼\u200b"));
        assertEquals("신제품버거(l)", normalizer.key("신제품 버거 (L) 세트"));
        assertEquals("더블와퍼", normalizer.key("더블 와퍼"));
    }
}
