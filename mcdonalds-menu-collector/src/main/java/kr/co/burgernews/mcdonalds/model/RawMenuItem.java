package kr.co.burgernews.mcdonalds.model;

/** API에서 추출한 원본 필드. 날짜와 HTML 포함 이름은 수정하지 않는다. */
public record RawMenuItem(
        String id,
        String korName,
        String openTimeStart,
        String openTimeEnd,
        String description,
        String imageUrl
) {
    public RawMenuItem(String id, String korName, String openTimeStart, String openTimeEnd) {
        this(id, korName, openTimeStart, openTimeEnd, "", "");
    }
}
