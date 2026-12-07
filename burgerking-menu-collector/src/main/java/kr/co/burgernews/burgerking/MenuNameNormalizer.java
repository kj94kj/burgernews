package kr.co.burgernews.burgerking;

import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Pattern;

public final class MenuNameNormalizer {
    private static final Pattern SET_SUFFIX = Pattern.compile("\\s*(?:라지)?세트\\s*$");
    private static final Pattern WHITESPACE = Pattern.compile("[\\s\\u200B\\uFEFF]+", Pattern.UNICODE_CHARACTER_CLASS);
    private static final Pattern LARGE_VARIANT = Pattern.compile("\\(l\\)");

    public String normalize(String menuName) {
        if (menuName == null) {
            return "";
        }
        String spaced = WHITESPACE.matcher(menuName).replaceAll(" ").trim();
        return SET_SUFFIX.matcher(spaced).replaceFirst("").trim();
    }

    public String key(String menuName) {
        String normalized = Normalizer.normalize(normalize(menuName), Normalizer.Form.NFKC);
        return WHITESPACE.matcher(normalized).replaceAll("").toLowerCase(Locale.ROOT);
    }

    public boolean hasSetSuffix(String menuName) {
        return menuName != null && SET_SUFFIX.matcher(
                WHITESPACE.matcher(menuName).replaceAll(" ").trim()).find();
    }

    public boolean isLargeVariant(String menuName) {
        return LARGE_VARIANT.matcher(key(menuName)).find();
    }
}
