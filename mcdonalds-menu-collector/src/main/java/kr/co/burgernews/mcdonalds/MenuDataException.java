package kr.co.burgernews.mcdonalds;

import java.io.IOException;

/** API 응답 구조나 데이터가 예상과 다를 때 발생하는 복구 가능한 오류. */
public final class MenuDataException extends IOException {
    public MenuDataException(String message) {
        super(message);
    }

    public MenuDataException(String message, Throwable cause) {
        super(message, cause);
    }
}
