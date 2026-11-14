package kr.co.burgernews.mcdonalds;

import kr.co.burgernews.mcdonalds.model.MenuItem;
import kr.co.burgernews.mcdonalds.model.MenuType;

import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

public final class ConsoleReporter {
    public void print(List<MenuItem> menus) {
        System.out.println("수집한 고유 메뉴: " + menus.size() + "개");
        for (MenuType type : MenuType.values()) {
            List<MenuItem> group = menus.stream().filter(menu -> menu.type() == type).toList();
            if (group.isEmpty()) {
                continue;
            }
            System.out.println(System.lineSeparator() + "[" + type.displayName() + "] " + group.size() + "개");
            System.out.println("메뉴 이름 | openTimeStart | openTimeEnd");
            for (MenuItem menu : group) {
                System.out.println(menu.normalizedName() + " | "
                        + menu.openTimeStart() + " | " + menu.openTimeEnd());
            }
        }
        printNormalizedNameCollisions(menus);
    }

    private static void printNormalizedNameCollisions(List<MenuItem> menus) {
        Map<String, List<MenuItem>> byName = menus.stream()
                .collect(Collectors.groupingBy(MenuItem::normalizedName));
        List<Map.Entry<String, List<MenuItem>>> collisions = byName.entrySet().stream()
                .filter(entry -> entry.getValue().size() > 1)
                .toList();
        if (collisions.isEmpty()) {
            return;
        }

        System.out.println(System.lineSeparator() + "[정규화 후 이름이 같은 상품 - 원본 추적 정보]");
        for (Map.Entry<String, List<MenuItem>> collision : collisions) {
            System.out.println("- " + collision.getKey());
            for (MenuItem menu : collision.getValue()) {
                System.out.println("  ID=" + menu.id() + ", 원본=" + menu.originalName());
            }
        }
    }
}
