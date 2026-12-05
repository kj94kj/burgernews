package kr.co.burgernews.lotteria;

@FunctionalInterface
public interface MenuHtmlFetcher {
    String fetchMenuHtml() throws MenuCollectionException;
}
