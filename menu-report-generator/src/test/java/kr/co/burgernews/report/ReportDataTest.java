package kr.co.burgernews.report;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class ReportDataTest {
    private ObjectNode collectedSource() throws Exception {
        try (var stream = getClass().getResourceAsStream("/burgerking-collected-source.json")) {
            assertNotNull(stream);
            return (ObjectNode) new ObjectMapper().readTree(stream);
        }
    }

    @Test
    void calculatesFromActualCollectedValuesAndWarnsAboutUnknownChannels() throws Exception {
        var data = ReportData.from(collectedSource());
        var comparison = data.path("comparison");
        assertEquals(4500, comparison.path("priceDifference").asInt());
        assertEquals("60.8", comparison.path("priceChangePercent").asText());
        assertEquals("1.61", comparison.path("priceRatio").asText());
        assertEquals(96, comparison.path("weightDifference").asInt());
        assertEquals("33.6", comparison.path("weightChangePercent").asText());
        assertEquals("1.34", comparison.path("weightRatio").asText());
        assertEquals(3115, comparison.path("newPricePer100gWon").asInt());
        assertEquals(2587, comparison.path("representativePricePer100gWon").asInt());
        assertEquals("20.4", comparison.path("unitPriceChangePercent").asText());
        assertFalse(comparison.path("sameSalesChannelConfirmed").asBoolean());
        assertTrue(data.path("priceComparisonWarnings").toString().contains("수집된 가격 기준"));
        assertEquals("숙취를 꽉 눌러주는 묵직한 한 입", data.path("newMenu").path("officialDescription").asText());
    }

    @Test
    void missingDataIsNullInsteadOfFabricatedOrDividedByZero() throws Exception {
        var source = collectedSource();
        ((ObjectNode) source.path("representative")).put("WeightG", "");
        var data = ReportData.from(source);
        assertTrue(data.path("comparison").path("weightRatio").isNull());
        assertTrue(data.path("comparison").path("unitPriceChangePercent").isNull());
        assertEquals(4500, data.path("comparison").path("priceDifference").asInt());
        assertTrue(data.path("limitations").toString().contains("WeightG 데이터가 누락"));
    }

    @Test
    void rejectsCorruptNumericDataBeforeCallingApi() throws Exception {
        var source = collectedSource();
        ((ObjectNode) source.path("representative")).put("WeightG", "0");
        assertThrows(IllegalArgumentException.class, () -> ReportData.from(source));
    }

    @Test
    void refusesMismatchedIdentityButAcceptsMissingImage() throws Exception {
        var source = collectedSource();
        ((ObjectNode) source.path("newMenu")).put("Key", "와퍼");
        assertThrows(IllegalArgumentException.class, () -> ReportData.from(source));
        var missingImage = collectedSource();
        ((ObjectNode) missingImage.path("content")).put("imageUrl", "");
        var data = ReportData.from(missingImage);
        assertTrue(data.path("newMenu").path("officialImageUrl").asText().isBlank());
        assertTrue(data.path("limitations").toString().contains("공식 상품 이미지가 누락"));
    }
}
