package com.keepeat.backend.integration;

import com.keepeat.backend.domain.common.exception.RateLimitExceededException;
import com.keepeat.backend.domain.security.RedisRateLimitCounter;
import com.keepeat.backend.domain.security.RequestRateLimiter;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.context.annotation.Bean;
import org.springframework.data.redis.connection.lettuce.LettuceConnectionFactory;
import org.springframework.data.redis.core.StringRedisTemplate;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpServletRequest;
import org.springframework.security.test.web.servlet.setup.SecurityMockMvcConfigurers;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.context.WebApplicationContext;
import org.testcontainers.containers.GenericContainer;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.awaitility.Awaitility.await;
import static org.junit.jupiter.api.Assertions.assertTimeout;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest
@ActiveProfiles("test")
class RequestRateLimiterIntegrationTest {

    private static final Duration LOGIN_WINDOW = Duration.ofMinutes(15);

    @TestConfiguration(proxyBeanMethods = false)
    static class RedisConfiguration {

        @Bean
        @ServiceConnection(name = "redis")
        GenericContainer<?> redis() {
            return new GenericContainer<>("redis:8-alpine").withExposedPorts(6379);
        }
    }

    @Autowired
    private WebApplicationContext context;

    @Autowired
    private StringRedisTemplate redisTemplate;

    @Autowired
    private GenericContainer<?> redis;

    private final List<LettuceConnectionFactory> connections = new ArrayList<>();

    private final String action = "test-" + UUID.randomUUID();

    @AfterEach
    void closeConnections() {
        connections.forEach(LettuceConnectionFactory::destroy);
    }

    @Test
    @DisplayName("파드 2개가 번갈아 받아도 횟수를 합쳐서 10번까지만 허용한다")
    void limitIsSharedBetweenPods() {
        RequestRateLimiter podA = pod();
        RequestRateLimiter podB = pod();

        int passed = 0;
        for (int i = 0; i < 26; i++) {
            if (passes(i % 2 == 0 ? podA : podB, "192.0.2.1", "user@test.com", 10, LOGIN_WINDOW)) {
                passed++;
            }
        }

        assertThat(passed).isEqualTo(10);
    }

    @Test
    @DisplayName("한 IP의 전체 한도도 파드끼리 합산하고 다른 IP에는 영향을 주지 않는다")
    void perIpLimitIsSharedBetweenPods() {
        RequestRateLimiter podA = pod();
        RequestRateLimiter podB = pod();

        int passed = 0;
        for (int i = 0; i < 30; i++) {
            if (passes(i % 2 == 0 ? podA : podB, "192.0.2.1", "user" + i + "@test.com", 2, LOGIN_WINDOW)) {
                passed++;
            }
        }

        assertThat(passed).isEqualTo(20);
        assertThat(passes(podA, "192.0.2.2", "user0@test.com", 2, LOGIN_WINDOW)).isTrue();
    }

    @Test
    @DisplayName("두 파드에 동시에 들어온 요청을 하나도 빠뜨리지 않고 센다")
    void concurrentRequestsAreAllCounted() throws Exception {
        List<RequestRateLimiter> pods = List.of(pod(), pod());
        int requests = 80;
        CountDownLatch start = new CountDownLatch(1);
        List<Future<Boolean>> results = new ArrayList<>();

        try (ExecutorService executor = Executors.newFixedThreadPool(requests)) {
            for (int i = 0; i < requests; i++) {
                RequestRateLimiter pod = pods.get(i % pods.size());
                results.add(executor.submit(() -> {
                    start.await();
                    return passes(pod, "192.0.2.1", "user@test.com", 10, LOGIN_WINDOW);
                }));
            }
            start.countDown();
        }

        int passed = 0;
        for (Future<Boolean> result : results) {
            if (result.get()) {
                passed++;
            }
        }
        assertThat(passed).isEqualTo(10);
        assertThat(redisTemplate.opsForValue().multiGet(redisTemplate.keys("rate-limit:" + action + ":*")))
                .containsExactly("80", "80");
    }

    @Test
    @DisplayName("제한된 동안 요청이 계속 와도 시간 창이 끝나면 다시 허용한다")
    void limitIsReleasedWhenTheWindowEnds() {
        RequestRateLimiter podA = pod();
        RequestRateLimiter podB = pod();
        Duration window = Duration.ofSeconds(2);

        assertThat(passes(podA, "192.0.2.1", "user@test.com", 1, window)).isTrue();
        assertThat(passes(podB, "192.0.2.1", "user@test.com", 1, window)).isFalse();

        await().atMost(Duration.ofSeconds(10)).pollInterval(Duration.ofMillis(200))
                .until(() -> passes(podB, "192.0.2.1", "user@test.com", 1, window));
        assertThat(passes(podA, "192.0.2.1", "user@test.com", 1, window)).isFalse();
    }

    @Test
    @DisplayName("거절할 때 다른 파드가 연 시간 창의 남은 시간을 알려준다")
    void retryAfterUsesTheSharedWindow() {
        RequestRateLimiter podA = pod();
        RequestRateLimiter podB = pod();
        passes(podA, "192.0.2.1", "user@test.com", 1, LOGIN_WINDOW);
        redisTemplate.keys("rate-limit:" + action + ":*")
                .forEach(key -> redisTemplate.expire(key, Duration.ofMinutes(5)));

        assertThatThrownBy(() -> podB.check(request("192.0.2.1"), action, "user@test.com", 1, LOGIN_WINDOW))
                .isInstanceOfSatisfying(RateLimitExceededException.class, exception ->
                        assertThat(exception.getRetryAfterSeconds()).isBetween(290L, 300L));
    }

    @Test
    @DisplayName("같은 이메일로 11번째 로그인하면 429와 Retry-After로 응답한다")
    void eleventhLoginIsRejectedWithRetryAfter() throws Exception {
        MockMvc mockMvc = mockMvc();
        String email = UUID.randomUUID() + "@test.com";

        for (int i = 0; i < 10; i++) {
            login(mockMvc, email).andExpect(status().isUnauthorized());
        }

        String retryAfter = login(mockMvc, email)
                .andExpect(status().isTooManyRequests())
                .andExpect(header().exists(HttpHeaders.RETRY_AFTER))
                .andExpect(jsonPath("$.code").value("RATE_LIMIT_EXCEEDED"))
                .andReturn().getResponse().getHeader(HttpHeaders.RETRY_AFTER);
        assertThat(Long.parseLong(retryAfter)).isBetween(840L, 900L);
    }

    @Test
    @DisplayName("Redis가 멈춘 동안에는 로그인을 제한 없이 처리하고 Redis가 돌아오면 다시 제한한다")
    void loginIsNotLimitedWhileRedisIsDown() throws Exception {
        MockMvc mockMvc = mockMvc();
        String email = UUID.randomUUID() + "@test.com";
        for (int i = 0; i < 10; i++) {
            login(mockMvc, email).andExpect(status().isUnauthorized());
        }
        login(mockMvc, email).andExpect(status().isTooManyRequests());

        redis.getDockerClient().pauseContainerCmd(redis.getContainerId()).exec();
        try {
            assertTimeout(Duration.ofSeconds(5),
                    () -> login(mockMvc, email).andExpect(status().isUnauthorized()));
        } finally {
            redis.getDockerClient().unpauseContainerCmd(redis.getContainerId()).exec();
        }

        login(mockMvc, email).andExpect(status().isTooManyRequests());
    }

    private MockMvc mockMvc() {
        return MockMvcBuilders.webAppContextSetup(context)
                .apply(SecurityMockMvcConfigurers.springSecurity())
                .build();
    }

    private RequestRateLimiter pod() {
        LettuceConnectionFactory connection =
                new LettuceConnectionFactory(redis.getHost(), redis.getFirstMappedPort());
        connection.afterPropertiesSet();
        connection.start();
        connections.add(connection);
        return new RequestRateLimiter(new RedisRateLimitCounter(new StringRedisTemplate(connection)));
    }

    private boolean passes(RequestRateLimiter pod, String address, String subject, int maxRequests, Duration window) {
        try {
            pod.check(request(address), action, subject, maxRequests, window);
            return true;
        } catch (RateLimitExceededException e) {
            return false;
        }
    }

    private static MockHttpServletRequest request(String address) {
        MockHttpServletRequest request = new MockHttpServletRequest();
        request.setRemoteAddr(address);
        return request;
    }

    private static ResultActions login(MockMvc mockMvc, String email) throws Exception {
        return mockMvc.perform(post("/api/users/login")
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                        {"email": "%s", "password": "wrong-password"}
                        """.formatted(email)));
    }
}
