package kr.co.burgernews.lotteria;

import java.io.PrintStream;
import java.util.List;

public final class ConsoleReporter {
    public void print(List<MenuItem> menus, PrintStream out) {
        out.printf("%-12s | %-36s | %-10s | %s%n", "상품 ID", "상품명", "가격", "NEW 배지");
        out.println("-".repeat(75));
        for (MenuItem menu : menus) {
            out.printf("%-12s | %-36s | %-10s | %s%n", menu.menuCode(),
                    menu.menuName(), menu.price(), menu.newTag() ? "Y" : "N");
        }
        long newCount = menus.stream().filter(MenuItem::newTag).count();
        out.printf("%n총 %d개 (상품 ID 기준 중복 제거), NEW 배지 %d개%n", menus.size(), newCount);
    }
}
