package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.List;
import java.util.Set;

/** All arithmetic happens here, using unrounded prices and weights from collected CSV rows. */
final class ReportData {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final BigDecimal HUNDRED = new BigDecimal("100");

    static ObjectNode from(JsonNode source) {
        if (source.hasNonNull("inputError")) throw new IllegalArgumentException(source.path("inputError").asText());
        JsonNode item = source.path("newMenu");
        JsonNode rep = source.path("representative");
        JsonNode content = source.path("content");
        String brand = item.path("Brand").asText();
        String key = item.path("Key").asText();
        if (!Set.of("BurgerKing", "McDonalds", "Lotteria").contains(brand)
                || key.isBlank() || item.path("Name").asText().isBlank()) {
            throw new IllegalArgumentException("Missing menu identity or unsupported brand.");
        }
        if (!content.isMissingNode() && !content.isNull()
                && (!brand.equals(content.path("Brand").asText()) || !key.equals(content.path("Key").asText()))) {
            throw new IllegalArgumentException("Content row does not match menu identity.");
        }
        if (!rep.isMissingNode() && !rep.isNull() && !brand.equals(rep.path("Brand").asText())) {
            throw new IllegalArgumentException("Representative row belongs to another brand.");
        }
        if ("Representative".equals(content.path("Role").asText()) || key.equals(rep.path("Key").asText())) {
            throw new IllegalArgumentException("Representative menus are comparison targets only.");
        }
        List<String> limits = new ArrayList<>();
        BigDecimal price = positive(item, "NewPrice", limits);
        BigDecimal weight = positive(item, "NewWeightG", limits);
        ObjectNode repFacts = rep.isObject() ? ((ObjectNode) rep).deepCopy() : JSON.createObjectNode();
        if (!repFacts.has("Price")) repFacts.set("Price", item.path("RepresentativePrice"));
        if (!repFacts.has("WeightG")) repFacts.set("WeightG", item.path("RepresentativeWeightG"));
        BigDecimal repPrice = positive(repFacts, "Price", limits);
        BigDecimal repWeight = positive(repFacts, "WeightG", limits);
        String description = textOrFallback(content, item, "description");
        String imageUrl = textOrFallback(content, item, "imageUrl");
        if (description.isBlank()) limits.add("공식 설명이 누락되었습니다. 재료·맛·콘셉트를 추정하지 마세요.");
        if (imageUrl.isBlank()) limits.add("공식 상품 이미지가 누락되었습니다. 외형이나 구성을 추정하지 마세요.");
        ObjectNode input = JSON.createObjectNode();
        input.put("menuKey", brand + "|" + key);
        input.put("brand", brand);
        ObjectNode menu = input.putObject("newMenu");
        menu.put("name", item.path("Name").asText());
        menu.put("priceWon", price);
        menu.put("weightG", weight);
        menu.put("collectedPricePer100gWon", positive(item, "NewPricePer100g", limits));
        menu.put("officialDescription", description);
        menu.put("officialImageUrl", imageUrl);
        menu.put("priceChannel", item.path("NewPriceChannel").asText("unknown"));
        menu.put("priceSource", item.path("NewPriceSource").asText());
        ObjectNode representative = input.putObject("representative");
        representative.put("name", rep.path("Name").asText(item.path("RepresentativeMenu").asText()));
        representative.put("priceWon", repPrice);
        representative.put("weightG", repWeight);
        representative.put("officialDescription", rep.path("description").asText());
        representative.put("priceChannel", rep.path("PriceChannel").asText("unknown"));
        representative.put("priceSource", rep.path("PriceSource").asText());
        ObjectNode comparison = input.putObject("comparison");
        compare(comparison, "price", price, repPrice);
        compare(comparison, "weight", weight, repWeight);
        BigDecimal unit = per100g(price, weight);
        BigDecimal repUnit = per100g(repPrice, repWeight);
        comparison.put("newPricePer100gWon", rounded(unit, 0));
        comparison.put("representativePricePer100gWon", rounded(repUnit, 0));
        comparison.put("unitPriceChangePercent", percent(unit, repUnit));
        String channel = menu.path("priceChannel").asText();
        boolean comparable = !channel.isBlank() && !"unknown".equalsIgnoreCase(channel)
                && channel.equals(representative.path("priceChannel").asText());
        comparison.put("sameSalesChannelConfirmed", comparable);
        List<String> priceWarnings = new ArrayList<>();
        if (!comparable) priceWarnings.add("가격 판매 채널이 불명확하거나 서로 다릅니다. 수집된 가격 기준의 참고 비교입니다.");
        if (price == null || repPrice == null) priceWarnings.add("가격 누락으로 가격 차이와 가격 변화율을 계산할 수 없습니다.");
        if (unit == null || repUnit == null) priceWarnings.add("가격 또는 중량 누락으로 중량 대비 가성비를 완전히 비교할 수 없습니다.");
        input.set("priceComparisonWarnings", JSON.valueToTree(priceWarnings));
        limits.add("null은 누락값입니다. 확인 가능한 항목만 분석하고, 공식 설명에 없는 재료·맛·건강 효능을 추정하지 마세요.");
        input.set("limitations", JSON.valueToTree(limits));
        return input;
    }

    private static String textOrFallback(JsonNode preferred, JsonNode fallback, String field) {
        // An explicitly empty current field is a missing value, not permission to resurrect stale content.
        return (preferred.has(field) ? preferred.path(field) : fallback.path(field)).asText("").strip();
    }

    private static BigDecimal positive(JsonNode node, String key, List<String> limits) {
        String value = node.path(key).asText("").strip();
        if (value.isEmpty()) {
            limits.add(key + " 데이터가 누락되어 해당 수치 분석은 할 수 없습니다.");
            return null;
        }
        BigDecimal number;
        try { number = new BigDecimal(value); }
        catch (NumberFormatException e) { throw new IllegalArgumentException("Invalid collected number: " + key); }
        if (number.signum() <= 0) throw new IllegalArgumentException("Nonpositive collected number: " + key);
        return number;
    }

    private static void compare(ObjectNode out, String prefix, BigDecimal value, BigDecimal reference) {
        out.put(prefix + "Difference", value == null || reference == null ? null : value.subtract(reference));
        out.put(prefix + "ChangePercent", percent(value, reference));
        out.put(prefix + "Ratio", value == null || reference == null ? null : value.divide(reference, 2, RoundingMode.HALF_UP));
    }

    private static BigDecimal per100g(BigDecimal price, BigDecimal weight) {
        return price == null || weight == null ? null : price.multiply(HUNDRED).divide(weight, 12, RoundingMode.HALF_UP);
    }

    private static BigDecimal percent(BigDecimal value, BigDecimal reference) {
        return value == null || reference == null ? null
                : value.subtract(reference).multiply(HUNDRED).divide(reference, 1, RoundingMode.HALF_UP);
    }

    private static BigDecimal rounded(BigDecimal value, int scale) {
        return value == null ? null : value.setScale(scale, RoundingMode.HALF_UP);
    }
}
