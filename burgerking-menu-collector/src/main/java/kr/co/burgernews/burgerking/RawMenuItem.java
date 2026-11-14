package kr.co.burgernews.burgerking;

public record RawMenuItem(
        String menuCode,
        String menuName,
        String imageUrl,
        boolean newTag
) {
}
