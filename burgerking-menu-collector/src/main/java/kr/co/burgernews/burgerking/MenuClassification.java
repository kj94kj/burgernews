package kr.co.burgernews.burgerking;

public enum MenuClassification {
    NEW("신메뉴"),
    DEFAULT("기본메뉴"),
    UNKNOWN_DATE("날짜확인불가");

    private final String displayName;

    MenuClassification(String displayName) {
        this.displayName = displayName;
    }

    public String displayName() {
        return displayName;
    }
}
