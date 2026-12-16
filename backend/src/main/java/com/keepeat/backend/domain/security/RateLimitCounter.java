package com.keepeat.backend.domain.security;

import java.time.Duration;

public interface RateLimitCounter {

    Window increment(String key, Duration window);

    record Window(long count, long remainingMillis) {
    }
}
