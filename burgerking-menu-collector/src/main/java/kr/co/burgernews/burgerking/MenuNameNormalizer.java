package kr.co.burgernews.burgerking;

import java.util.regex.Pattern;

public final class MenuNameNormalizer {
    private static final Pattern SET_SUFFIX = Pattern.compile("\\s*(?:라지)?세트\\s*$");

    public String normalize(String menuName) {
        if (menuName == null) {
            return "";
        }
        return SET_SUFFIX.matcher(menuName.trim()).replaceFirst("").trim();
    }
}
