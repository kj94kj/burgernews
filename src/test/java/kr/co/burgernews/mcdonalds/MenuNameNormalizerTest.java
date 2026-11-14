package kr.co.burgernews.mcdonalds;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import static org.junit.jupiter.api.Assertions.assertEquals;

class MenuNameNormalizerTest {
    private final MenuNameNormalizer normalizer = new MenuNameNormalizer();

    @ParameterizedTest
    @CsvSource(delimiter = '|', quoteCharacter = '"', textBlock = """
            빅아치<sub class=reg>™</sub> 세트 | 빅아치™
            1955<sub>®</sub> 버거 세트       | 1955® 버거
            불고기 버거                     | 불고기 버거
            "  빅맥&nbsp;  세트  "          | 빅맥
            "세트 메뉴"                     | 세트 메뉴
            세트메뉴                         | 세트메뉴
            "스페셜 세트 메뉴 세트"         | 스페셜 세트 메뉴
            "AT&amp;T 버거 세트"            | AT&T 버거
            ""                              | ""
            "   "                           | ""
            """)
    void normalizesMenuName(String input, String expected) {
        assertEquals(expected, normalizer.normalize(input));
    }

    @Test
    void nullBecomesEmptyString() {
        assertEquals("", normalizer.normalize(null));
    }
}
