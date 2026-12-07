package kr.co.burgernews.burgerking;

import java.io.PrintStream;
import java.util.List;

public final class ConsoleReporter {
    public void print(List<MenuItem> menus, PrintStream out) {
        out.printf("%-12s | %-32s | %-10s | %-12s | %s%n",
                "메뉴코드", "메뉴명", "이미지날짜", "분류", "NEW 태그");
        out.println("-".repeat(92));
        for (MenuItem menu : menus) {
            out.printf("%-12s | %-32s | %-10s | %-12s | %s%n",
                    menu.menuCode(),
                    menu.menuName(),
                    menu.imageDate() == null ? "-" : menu.imageDate(),
                    menu.classification().displayName(),
                    menu.newTag() ? "Y" : "N");
            out.printf("  이미지: %s%n", menu.imageUrl().isBlank() ? "-" : menu.imageUrl());
        }
        out.printf("%n총 %d개 (메뉴 식별 키 기준 중복 제거 후)%n", menus.size());
    }
}
