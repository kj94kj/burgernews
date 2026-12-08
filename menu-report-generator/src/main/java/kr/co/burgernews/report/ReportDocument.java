package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.regex.Pattern;

/** Parse only analysis paragraphs. Numeric fields always come directly from ReportData. */
final class ReportDocument {
    static final Map<String, String> SECTIONS = new LinkedHashMap<>();
    static {
        SECTIONS.put("메뉴 특징", "menuFeatures");
        SECTIONS.put("가격 비교", "priceAnalysis");
        SECTIONS.put("중량 비교", "weightAnalysis");
        SECTIONS.put("가성비 분석", "valueAnalysis");
        SECTIONS.put("종합 평가", "overallAssessment");
    }
    private static final Pattern HEADING = Pattern.compile(
            "(?m)^[\\t ]*(?:#{1,6}[\\t ]*)?(?:\\*\\*)?(?:[1-5][.)][\\t ]*)?"
                    + "(메뉴 특징|가격 비교|중량 비교|가성비 분석|종합 평가)(?:\\*\\*)?[\\t ]*[:：]?[\\t ]*\\r?$");

    static ObjectNode create(JsonNode data) {
        ObjectNode document = new ObjectMapper().createObjectNode();
        document.put("schemaVersion", 1);
        document.put("menuKey", data.path("menuKey").asText());
        document.put("brand", data.path("brand").asText());
        document.put("menuName", data.path("newMenu").path("name").asText());
        document.put("representativeMenuName", data.path("representative").path("name").asText());
        document.putNull("generatedAt");
        document.set("newMenu", data.path("newMenu").deepCopy());
        document.set("representative", data.path("representative").deepCopy());
        document.set("comparison", data.path("comparison").deepCopy());
        document.set("priceComparisonWarnings", data.path("priceComparisonWarnings").deepCopy());
        for (String field : SECTIONS.values()) document.putNull(field);
        document.put("model", "gpt-4o");
        document.putNull("responseModel");
        document.putNull("tokenUsage");
        document.putNull("reportText");
        return document;
    }

    static boolean applyText(ObjectNode document, String text) {
        String report = text.strip().replace("\r\n", "\n").replace('\r', '\n');
        document.put("reportText", report);
        var matcher = HEADING.matcher(report);
        String field = null;
        int start = 0;
        var found = new java.util.HashSet<String>();
        boolean unique = true;
        while (matcher.find()) {
            if (field != null) document.put(field, report.substring(start, matcher.start()).strip());
            field = SECTIONS.get(matcher.group(1));
            if (!found.add(field)) unique = false;
            start = matcher.end();
        }
        if (field != null) document.put(field, report.substring(start).strip());
        int characters = report.codePointCount(0, report.length());
        document.put("reportCharactersIncludingWhitespace", characters);
        boolean complete = unique && found.size() == SECTIONS.size()
                && SECTIONS.values().stream().allMatch(key -> !document.path(key).asText("").isBlank());
        document.put("sectionsComplete", complete);
        document.put("within400To600Characters", characters >= 400 && characters <= 600);
        return complete && characters >= 400 && characters <= 600;
    }
}
