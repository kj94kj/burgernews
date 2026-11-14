package kr.co.burgernews.mcdonalds;

import java.io.IOException;

@FunctionalInterface
public interface MenuPageFetcher {
    MenuPage fetchPage(int page, int viewRows) throws IOException, InterruptedException;
}
