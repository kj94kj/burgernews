package kr.co.burgernews.lotteria;

import java.net.URI;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.jsoup.Jsoup;
import org.jsoup.nodes.Document;
import org.jsoup.nodes.Element;

public final class MenuHtmlParser {
    public List<MenuItem> parse(String html, URI pageUrl) throws MenuCollectionException {
        if (html == null || html.isBlank()) {
            throw new MenuCollectionException("롯데리아 메뉴 HTML 응답이 비어 있습니다.");
        }

        Document document = Jsoup.parse(html, pageUrl.toString());
        Element burgerSection = document.select("section.mn-section").stream()
                .filter(section -> {
                    Element title = section.selectFirst(".mn-section-title");
                    return title != null && "버거".equals(title.text());
                })
                .findFirst()
                .orElseThrow(() -> new MenuCollectionException("롯데리아 HTML에서 버거 카테고리를 찾지 못했습니다."));

        List<Element> cards = burgerSection.select(".mn-card");
        if (cards.isEmpty()) {
            throw new MenuCollectionException("롯데리아 버거 카테고리에 상품 카드가 없습니다.");
        }

        Map<String, MenuItem> byId = new LinkedHashMap<>();
        for (Element card : cards) {
            Element body = card.selectFirst(".mn-card-body");
            Element name = card.selectFirst(".mn-card-name");
            Element price = card.selectFirst(".mn-card-price");
            Element image = card.selectFirst(".mn-card-img");
            String id = body == null ? "" : body.id().trim();
            String menuName = name == null ? "" : name.text().trim();
            String menuPrice = price == null ? "" : price.text().trim();
            String imageUrl = image == null ? "" : image.absUrl("src");
            if (id.isEmpty() || menuName.isEmpty() || menuPrice.isEmpty() || imageUrl.isEmpty()) {
                throw new MenuCollectionException("롯데리아 버거 상품 카드의 필수 값이 없습니다: "
                        + (id.isEmpty() ? "ID 없음" : id));
            }

            boolean newTag = body.select(".mn-badge").stream()
                    .anyMatch(badge -> "NEW".equals(badge.text()));
            MenuItem existing = byId.get(id);
            if (existing == null) {
                byId.put(id, new MenuItem(id, menuName, menuPrice, imageUrl, newTag));
            } else if (newTag && !existing.newTag()) {
                byId.put(id, new MenuItem(id, existing.menuName(), existing.price(), existing.imageUrl(), true));
            }
        }
        return List.copyOf(byId.values());
    }
}
