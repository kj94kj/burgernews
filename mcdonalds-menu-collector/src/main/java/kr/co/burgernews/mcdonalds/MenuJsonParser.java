package kr.co.burgernews.mcdonalds;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import kr.co.burgernews.mcdonalds.model.RawMenuItem;

import java.util.ArrayList;
import java.net.URI;
import java.util.List;
import java.util.logging.Logger;

/** JSON 파싱과 API 응답 구조 검사를 HTTP 호출에서 분리한다. */
public final class MenuJsonParser {
    private static final Logger LOGGER = Logger.getLogger(MenuJsonParser.class.getName());
    private final ObjectMapper objectMapper;

    public MenuJsonParser() {
        this(new ObjectMapper());
    }

    MenuJsonParser(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    public MenuPage parse(String json) throws MenuDataException {
        final JsonNode root;
        try {
            root = objectMapper.readTree(json);
        } catch (JsonProcessingException e) {
            throw new MenuDataException("API 응답이 올바른 JSON이 아닙니다.", e);
        }
        if (root == null || !root.isObject()) {
            throw new MenuDataException("API 응답의 최상위 값이 객체가 아닙니다.");
        }

        JsonNode resultCode = root.get("resultCode");
        if (resultCode == null || !resultCode.canConvertToInt()) {
            throw new MenuDataException("resultCode가 없거나 숫자가 아닙니다.");
        }
        if (resultCode.asInt() != 100) {
            throw new MenuDataException("API 오류 resultCode=" + resultCode.asText()
                    + ", message=" + root.path("resultMessage").asText("(없음)"));
        }

        JsonNode resultObject = root.get("resultObject");
        if (resultObject == null || !resultObject.isObject()) {
            throw new MenuDataException("resultObject가 없거나 객체가 아닙니다.");
        }
        JsonNode listNode = resultObject.get("list");
        if (listNode == null || !listNode.isArray()) {
            throw new MenuDataException("resultObject.list가 없거나 배열이 아닙니다.");
        }

        Integer totalCount = readTotalCount(resultObject.get("totalCount"));
        List<RawMenuItem> items = new ArrayList<>();
        int index = 0;
        for (JsonNode itemNode : listNode) {
            index++;
            if (!itemNode.isObject()) {
                LOGGER.warning("객체가 아닌 메뉴 항목을 건너뜁니다: index=" + index);
                continue;
            }
            String id = scalarText(itemNode.get("seq"));
            String korName = textOrNull(itemNode.get("korName"));
            if (id == null || id.isBlank() || korName == null || korName.isBlank()) {
                LOGGER.warning("필수 필드(seq/korName)가 없는 메뉴를 건너뜁니다: index=" + index);
                continue;
            }
            items.add(new RawMenuItem(
                    id,
                    korName,
                    textOrEmpty(itemNode.get("openTimeStart")),
                    textOrEmpty(itemNode.get("openTimeEnd")),
                    textOrEmpty(itemNode.get("korContent")),
                    officialImageUrl(textOrEmpty(itemNode.get("pcImageUrl")))));
        }
        return new MenuPage(totalCount, items);
    }

    private static String officialImageUrl(String value) {
        if (value.isBlank()) {
            return "";
        }
        try {
            URI uri = URI.create("https://www.mcdonalds.co.kr/").resolve(value);
            if (!"https".equalsIgnoreCase(uri.getScheme())
                    || !"www.mcdonalds.co.kr".equalsIgnoreCase(uri.getHost())
                    || uri.getUserInfo() != null) {
                return "";
            }
            return uri.toASCIIString();
        } catch (IllegalArgumentException e) {
            LOGGER.warning("공식 이미지 URL 형식을 확인할 수 없어 빈 값으로 저장합니다.");
            return "";
        }
    }

    private static Integer readTotalCount(JsonNode node) throws MenuDataException {
        if (node == null || node.isNull()) {
            return null;
        }
        if (!node.canConvertToInt() || node.asInt() < 0) {
            throw new MenuDataException("totalCount가 올바른 음이 아닌 정수가 아닙니다.");
        }
        return node.asInt();
    }

    private static String scalarText(JsonNode node) {
        return node != null && node.isValueNode() && !node.isNull() ? node.asText() : null;
    }

    private static String textOrNull(JsonNode node) {
        return node != null && node.isTextual() ? node.asText() : null;
    }

    private static String textOrEmpty(JsonNode node) {
        return node == null || node.isNull() ? "" : node.isTextual() ? node.asText() : "";
    }
}
