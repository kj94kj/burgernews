package kr.co.burgernews.burgerking;

import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MenuJsonParserTest {
    private final MenuJsonParser parser = new MenuJsonParser();

    @Test
    void parsesMenusAndNewTagFromAllCategories() throws Exception {
        String json = """
                {
                  "body": {
                    "allMenuList": [
                      {
                        "menuInfo": [
                          {
                            "menuCd": "A001",
                            "menuNm": "와퍼 세트",
                            "menuImgPath": "https://img/2026/11/01/whopper.png",
                            "menuFlagList": [{"menuFlagPk": "01", "menuFlagNm": "NEW"}]
                          },
                          {
                            "menuCd": "A002",
                            "menuNm": "치즈와퍼",
                            "menuImgPath": "https://img/no-date.png",
                            "menuFlagList": [{"menuFlagPk": "02"}]
                          }
                        ]
                      },
                      {"menuInfo": []}
                    ]
                  }
                }
                """;

        List<RawMenuItem> result = parser.parse(json);

        assertEquals(2, result.size());
        assertEquals("A001", result.get(0).menuCode());
        assertTrue(result.get(0).newTag());
        assertFalse(result.get(1).newTag());
    }

    @Test
    void rejectsUnexpectedResponseShape() {
        assertThrows(MenuCollectionException.class, () -> parser.parse("{\"body\":{}}"));
    }
}
