package kr.co.burgernews.burgerking;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.HashSet;
import java.util.Set;

public final class MenuJsonParser {
    private final ObjectMapper objectMapper;

    public MenuJsonParser() {
        this(new ObjectMapper());
    }

    MenuJsonParser(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    public List<RawMenuItem> parse(String json) throws MenuCollectionException {
        final JsonNode root;
        try {
            root = objectMapper.readTree(json);
        } catch (IOException e) {
            throw new MenuCollectionException("메뉴 JSON을 읽을 수 없습니다.", e);
        }

        JsonNode allMenuList = root.path("body").path("allMenuList");
        if (!allMenuList.isArray()) {
            String serverMessage = root.path("header").path("error_text").asText("");
            String suffix = serverMessage.isBlank() ? "" : " 서버 메시지: " + serverMessage;
            throw new MenuCollectionException("응답에 body.allMenuList 배열이 없습니다." + suffix);
        }

        // A side/drink can also appear in recommendations. Exclude its identity
        // across all categories, rather than only skipping its category row.
        MenuNameNormalizer normalizer = new MenuNameNormalizer();
        Set<String> excludedCodes = new HashSet<>();
        Set<String> excludedNames = new HashSet<>();
        for (JsonNode category : allMenuList) {
            if (!isExcludedCategory(category) || !category.path("menuInfo").isArray()) {
                continue;
            }
            for (JsonNode menu : category.path("menuInfo")) {
                String code = text(menu, "menuCd");
                String name = normalizer.key(text(menu, "menuNm"));
                if (!code.isBlank()) excludedCodes.add(code);
                if (!name.isBlank()) excludedNames.add(name);
            }
        }
        List<RawMenuItem> menus = new ArrayList<>();
        for (JsonNode category : allMenuList) {
            if (isExcludedCategory(category)) {
                continue;
            }
            JsonNode menuInfo = category.path("menuInfo");
            if (!menuInfo.isArray()) {
                continue;
            }
            for (JsonNode menu : menuInfo) {
                String menuCode = text(menu, "menuCd");
                String menuName = text(menu, "menuNm");
                if (menuCode.isBlank() || menuName.isBlank()) {
                    continue;
                }
                if (excludedCodes.contains(menuCode) || excludedNames.contains(normalizer.key(menuName))) {
                    continue;
                }
                menus.add(new RawMenuItem(
                        menuCode,
                        menuName,
                        text(menu, "menuImgPath"),
                        hasNewTag(menu.path("menuFlagList"))));
            }
        }
        return menus;
    }

    private boolean isExcludedCategory(JsonNode category) {
        String code = text(category, "menuCategoryCd");
        String name = text(category, "menuCategoryNm").replaceAll("\\s+", "")
                .replace("&amp;", "&").replace("＆", "&");
        return Set.of("K200016", "K200010", "K200020").contains(code)
                || Set.of("올데이스낵&올데이킹", "사이드", "음료&디저트").contains(name);
    }

    private boolean hasNewTag(JsonNode flags) {
        if (!flags.isArray()) {
            return false;
        }
        for (JsonNode flag : flags) {
            if ("01".equals(text(flag, "menuFlagPk"))
                    || "NEW".equalsIgnoreCase(text(flag, "menuFlagNm"))) {
                return true;
            }
        }
        return false;
    }

    private String text(JsonNode node, String fieldName) {
        JsonNode value = node.get(fieldName);
        return value == null || value.isNull() ? "" : value.asText("").trim();
    }
}
