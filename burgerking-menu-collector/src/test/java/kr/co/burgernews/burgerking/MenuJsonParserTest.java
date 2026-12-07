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
    void excludesCategoriesAndTheirDuplicatesInRecommendations() throws Exception {
        String json = """
                {"body":{"allMenuList":[
                  {"menuCategoryNm":"추천메뉴","menuInfo":[
                    {"menuCd":"burger","menuNm":"해장 와퍼"},
                    {"menuCd":"milk-copy","menuNm":"밀크 선데"},
                    {"menuCd":"coffee","menuNm":"아메리카노"},
                    {"menuCd":"side-copy","menuNm":"프렌치프라이(R)"},
                    {"menuCd":"allday-copy","menuNm":"올데이 버거 세트"}]},
                  {"menuCategoryCd":"K200016","menuInfo":[
                    {"menuCd":"allday","menuNm":"올데이 버거"}]},
                  {"menuCategoryNm":"사이드","menuInfo":[
                    {"menuCd":"side","menuNm":"프렌치프라이(R)"}]},
                  {"menuCategoryNm":"음료 &amp; 디저트","menuInfo":[
                    {"menuCd":"milk","menuNm":"밀크선데"},
                    {"menuCd":"coffee","menuNm":"아메리카노"}]}
                ]}}
                """;
        List<RawMenuItem> result = parser.parse(json);
        assertEquals(List.of("해장 와퍼"), result.stream().map(RawMenuItem::menuName).toList());
    }

    @Test
    void rejectsUnexpectedResponseShape() {
        assertThrows(MenuCollectionException.class, () -> parser.parse("{\"body\":{}}"));
    }
}
