package com.keepeat.backend.domain.security;

import com.keepeat.backend.domain.common.exception.RateLimitExceededException;
import jakarta.servlet.http.HttpServletRequest;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Component;

import java.time.Duration;

@Slf4j
@Component
@RequiredArgsConstructor
public class RequestRateLimiter {

    private final RateLimitCounter counter;

    public void check(HttpServletRequest request, String action, String subject, int maxRequests, Duration window) {
        String address = clientAddress(request);
        try {
            increment(action + ':' + address + ":*", maxRequests * 10, window);
            increment(action + ':' + address + ':' + Integer.toHexString(subject == null ? 0 : subject.hashCode()),
                    maxRequests, window);
        } catch (DataAccessException e) {
            log.error("요청 횟수를 세지 못해 제한 없이 통과: action={}, cause={}",
                    action, e.getMostSpecificCause().toString());
        }
    }

    private void increment(String key, int maxRequests, Duration window) {
        RateLimitCounter.Window current = counter.increment(key, window);

        if (current.count() > maxRequests) {
            // 윈도우 만료까지 남은 시간(올림, 최소 1초)을 Retry-After로 내려보낸다
            long retryAfterSeconds = Math.max(1, (current.remainingMillis() + 999) / 1000);
            throw new RateLimitExceededException(retryAfterSeconds);
        }
    }

    private String clientAddress(HttpServletRequest request) {
        // Forwarded 헤더는 신뢰 프록시 설정을 거친 뒤에만 Spring이 remoteAddr에 반영하도록 한다.
        return request.getRemoteAddr() == null ? "unknown" : request.getRemoteAddr();
    }
}
