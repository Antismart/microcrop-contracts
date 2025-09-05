import Test

// Main test runner for all Microcrop contract tests
pub fun main() {
    log("🚀 Starting Microcrop Contract Test Suite")
    log("=" * 50)
    
    // Run InsurancePool tests
    log("📋 Running InsurancePool Tests...")
    let insuranceTests = Test.runTests(path: "./InsurancePool_test.cdc")
    logTestResults("InsurancePool", insuranceTests)
    
    // Run WeatherOracle tests
    log("🌤️  Running WeatherOracle Tests...")
    let oracleTests = Test.runTests(path: "./WeatherOracle_test.cdc")
    logTestResults("WeatherOracle", oracleTests)
    
    // Run LiquidityProvider tests
    log("💧 Running LiquidityProvider Tests...")
    let liquidityTests = Test.runTests(path: "./LiquidityProvider_test.cdc")
    logTestResults("LiquidityProvider", liquidityTests)
    
    // Run Integration tests
    log("🔗 Running Integration Tests...")
    let integrationTests = Test.runTests(path: "./Integration_test.cdc")
    logTestResults("Integration", integrationTests)
    
    // Run Security tests
    log("🔐 Running Security Tests...")
    let securityTests = Test.runTests(path: "./Security_test.cdc")
    logTestResults("Security", securityTests)
    
    // Run Edge Cases tests
    log("⚠️  Running Edge Cases Tests...")
    let edgeCaseTests = Test.runTests(path: "./EdgeCases_test.cdc")
    logTestResults("Edge Cases", edgeCaseTests)
    
    log("=" * 50)
    log("✅ Test Suite Complete!")
}

pub fun logTestResults(testSuite: String, results: Test.TestResults) {
    log("  📊 " + testSuite + " Results:")
    log("    ✅ Passed: " + results.passed.toString())
    log("    ❌ Failed: " + results.failed.toString())
    log("    📈 Total:  " + (results.passed + results.failed).toString())
    
    if results.failed > 0 {
        log("    🚨 ATTENTION: Some tests failed!")
        for failure in results.failures {
            log("      - " + failure.testName + ": " + failure.error)
        }
    }
    log("")
}