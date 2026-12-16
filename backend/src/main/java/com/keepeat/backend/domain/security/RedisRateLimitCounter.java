package com.keepeat.backend.domain.security;

import lombok.RequiredArgsConstructor;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.data.redis.core.script.RedisScript;
import org.springframework.stereotype.Component;

import java.time.Duration;
import java.util.List;

@Component
@RequiredArgsConstructor
public class RedisRateLimitCounter implements RateLimitCounter {

    private static final String KEY_PREFIX = "rate-limit:";

    @SuppressWarnings("rawtypes")
    private static final RedisScript<List> INCREMENT_SCRIPT = RedisScript.of("""
            local count = redis.call('INCR', KEYS[1])
            if count == 1 then
                redis.call('PEXPIRE', KEYS[1], ARGV[1])
            end
            return {count, redis.call('PTTL', KEYS[1])}
            """, List.class);

    private final StringRedisTemplate redisTemplate;

    @Override
    @SuppressWarnings("unchecked")
    public Window increment(String key, Duration window) {
        List<Long> result = redisTemplate.execute(
                INCREMENT_SCRIPT, List.of(KEY_PREFIX + key), String.valueOf(window.toMillis()));
        return new Window(result.get(0), result.get(1));
    }
}
