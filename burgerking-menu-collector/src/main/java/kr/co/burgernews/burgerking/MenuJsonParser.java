package kr.co.burgernews.burgerking;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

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

        List<RawMenuItem> menus = new ArrayList<>();
        for (JsonNode category : allMenuList) {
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
                menus.add(new RawMenuItem(
                        menuCode,
                        menuName,
                        text(menu, "menuImgPath"),
                        hasNewTag(menu.path("menuFlagList"))));
            }
        }
        return menus;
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
