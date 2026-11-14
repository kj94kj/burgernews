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
}
