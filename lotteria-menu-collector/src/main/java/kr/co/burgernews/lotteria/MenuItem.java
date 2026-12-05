package kr.co.burgernews.lotteria;

public record MenuItem(
        String menuCode,
        String menuName,
        String price,
        String imageUrl,
        boolean newTag
) {
}
