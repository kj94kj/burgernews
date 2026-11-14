package kr.co.burgernews.mcdonalds;

import org.junit.jupiter.api.Test;

import java.time.LocalDateTime;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MenuDateParserTest {
    private final MenuDateParser parser = new MenuDateParser();

    @Test
    void parsesApiDateWithOrdinalSuffix() {
        assertEquals(LocalDateTime.of(2026, 10, 22, 0, 12),
                parser.parse("2026.October.22nd 00:12").orElseThrow());
        assertEquals(LocalDateTime.of(9999, 12, 31, 0, 12),
                parser.parse("9999.December.31st 00:12").orElseThrow());
    }

    @Test
    void invalidValueDoesNotThrow() {
        assertTrue(parser.parse("API 형식 변경").isEmpty());
        assertTrue(parser.parse("").isEmpty());
    }
}
