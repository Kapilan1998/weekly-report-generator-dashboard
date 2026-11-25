package com.technical.task.weeklyreportbackend;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;

// The "test" profile points at the separate weekly_report_dashboard_test schema, so this
// context-load check (which also runs Flyway and the demo seeder) never touches dev data.
@SpringBootTest
@ActiveProfiles("test")
class WeeklyReportBackendApplicationTests {

    @Test
    void contextLoads() {
    }

}
