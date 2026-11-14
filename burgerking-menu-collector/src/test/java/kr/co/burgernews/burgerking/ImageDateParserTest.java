package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;

import java.time.LocalDate;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ImageDateParserTest {
    private final ImageDateParser parser = new ImageDateParser();

    @Test
    void parsesDatePathFromImageUrl() {
        assertEquals(
                LocalDate.of(2026, 9, 15),
                parser.parse("https://cdn.example/menu/2026/09/15/image.png").orElseThrow());
    }

    @Test
    void returnsEmptyForMissingOrInvalidDate() {
        assertTrue(parser.parse("https://cdn.example/menu/image.png").isEmpty());
        assertTrue(parser.parse("https://cdn.example/2026/02/30/image.png").isEmpty());
    }
}
