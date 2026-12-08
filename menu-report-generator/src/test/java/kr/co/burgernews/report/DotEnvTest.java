package kr.co.burgernews.report;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class DotEnvTest {
    @Test
    void supportsBomExportQuotesCommentsAndEqualsWithoutLoggingSecrets() {
        assertEquals("test-key=", DotEnv.parseKey("\uFEFF# comment\nexport OPENAI_API_KEY = 'test-key=' # comment\n"));
        assertEquals("test-key", DotEnv.parseKey("OTHER=ignored\nOPENAI_API_KEY=test-key # comment\n"));
        assertThrows(IllegalArgumentException.class, () -> DotEnv.parseKey("OTHER=ignored"));
        var error = assertThrows(IllegalArgumentException.class,
                () -> DotEnv.parseKey("OPENAI_API_KEY='test secret'"));
        assertFalse(error.getMessage().contains("test secret"));
    }
}
