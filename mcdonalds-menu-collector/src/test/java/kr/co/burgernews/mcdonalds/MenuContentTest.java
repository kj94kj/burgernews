package kr.co.burgernews.mcdonalds;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import java.nio.file.Files;
import java.nio.file.Path;
import java.net.URI;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class MenuContentTest {
    @TempDir Path directory;

    @Test
    void reusesVerifiedListFieldsForNewMenuAndBigMacWithoutDetailRequests() throws Exception {
        // Relevant fields observed in the official list API on 2026-12-08.
        String description = "향긋한 트러플 랜치 소스와 프랑스식 알리고에<br>\r\n"
                + "매콤한 트러플 소스까지!<br>\r\n매콤하게 즐기는 크리스마스 한정 버거";
        var page = new MenuJsonParser().parse("""
                {"resultCode":100,"resultObject":{"totalCount":2,"list":[
                  {"seq":860,"korName":"크리스마스 핫 트러플 치즈 버거 세트",
                   "korContent":"향긋한 트러플 랜치 소스와 프랑스식 알리고에<br>\\r\\n매콤한 트러플 소스까지!<br>\\r\\n매콤하게 즐기는 크리스마스 한정 버거",
                   "pcImageUrl":"/upload/2026/11/Corp_PC_VIEW_772x530_26핫트러플치즈버거_EVM.png",
                   "openTimeStart":"2026.November.26th 00:12","openTimeEnd":"2026.December.27th 23:11"},
                  {"seq":178,"korName":"빅맥<sub class=reg>®</sub> 세트",
                   "korContent":"100% 순 쇠고기 패티 두 장에 빅맥<sub class=reg>®</sub>만의  특별한 소스.<br>입안에서 살살 녹는 치즈와 신선한 양상추, 양파, 그리고 피클까지.<br>50년 넘게 전 세계인의 입맛을 사로 잡은 버거의 대명사.\\r\\n<br><br>\\r\\n*판매 시간: 10:30AM~4AM",
                   "pcImageUrl":"/upload/2025/08/빅맥®_세트.png"}
                ]}}
                """);
        var menus = new MenuProcessor(new MenuNameNormalizer(), new MenuDateParser(),
                new MenuClassifier(2090, 5)).process(page.items());
        assertEquals(description, menus.get(0).description());
        assertEquals(URI.create("https://www.mcdonalds.co.kr/upload/2026/11/Corp_PC_VIEW_772x530_26핫트러플치즈버거_EVM.png").toASCIIString(), menus.get(0).imageUrl());
        assertEquals("빅맥®", menus.get(1).normalizedName());
        assertTrue(menus.get(1).description().contains("50년 넘게"));
        assertEquals(URI.create("https://www.mcdonalds.co.kr/upload/2025/08/빅맥®_세트.png").toASCIIString(), menus.get(1).imageUrl());
        Path csv = directory.resolve("menus.csv");
        new CsvMenuWriter().write(csv, menus);
        String saved = Files.readString(csv);
        assertTrue(saved.contains('"' + description + '"'));
        assertTrue(saved.contains(menus.get(0).imageUrl()));
    }

    @Test
    void missingContentIsEmptyAndCategoryDescriptionsAreNeverUsed() throws Exception {
        var page = new MenuJsonParser().parse("""
                {"resultCode":100,"resultObject":{"mainCategory":[{"description":"Category text"}],"list":[
                  {"seq":1,"korName":"Missing","korContent":null,"pcImageUrl":null},
                  {"seq":2,"korName":"External","pcImageUrl":"https://example.test/image.png"},
                  {"seq":3,"korName":"Invalid","pcImageUrl":"bad image path"}
                ]}}
                """);
        for (var item : page.items()) {
            assertEquals("", item.description());
            assertEquals("", item.imageUrl());
        }
    }
}
