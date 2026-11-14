package kr.co.burgernews.mcdonalds;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class MenuJsonParserTest {
    private final MenuJsonParser parser = new MenuJsonParser();

    @Test
    void extractsOnlyRequiredFields() throws Exception {
        MenuPage page = parser.parse("""
                {
                  "resultCode": 100,
                  "resultObject": {
                    "totalCount": 1,
                    "list": [{
                      "seq": 852,
                      "korName": "빅아치<sub>™</sub> 세트",
                      "openTimeStart": "2026.October.22nd 00:12",
                      "openTimeEnd": "2026.December.27th 23:11",
                      "unused": "무시"
                    }]
                  }
                }
                """);

        assertEquals(1, page.totalCount());
        assertEquals("852", page.items().get(0).id());
        assertEquals("빅아치<sub>™</sub> 세트", page.items().get(0).korName());
    }

    @Test
    void totalCountMayBeAbsent() throws Exception {
        MenuPage page = parser.parse("""
                {"resultCode":100,"resultObject":{"list":[]}}
                """);
        assertEquals(null, page.totalCount());
    }

    @Test
    void structureChangeBecomesDescriptiveException() {
        assertThrows(MenuDataException.class,
                () -> parser.parse("{\"resultCode\":100,\"resultObject\":{}}"));
    }
}
