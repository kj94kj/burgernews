package kr.co.burgernews.mcdonalds.model;

public enum MenuType {
    LIMITED("한정 메뉴"),
    REGULAR("일반 메뉴"),
    UNKNOWN("분류 불가");

    private final String displayName;

    MenuType(String displayName) {
        this.displayName = displayName;
    }

    public String displayName() {
        return displayName;
    }
}
