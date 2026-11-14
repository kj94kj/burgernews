package kr.co.burgernews.mcdonalds;

import org.jsoup.Jsoup;

/** HTML을 평문으로 바꾼 뒤 이름 끝의 독립된 '세트'만 제거한다. */
public final class MenuNameNormalizer {
    public String normalize(String korName) {
        if (korName == null || korName.isBlank()) {
            return "";
        }
        String plainText = Jsoup.parseBodyFragment(korName).text();
        String compact = plainText.replace('\u00A0', ' ').replaceAll("\\s+", " ").trim();
        return compact.replaceFirst("\\s+세트$", "").trim();
    }
}
