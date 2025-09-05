# Microcrop Smart Contract Test Suite

This comprehensive test suite validates all aspects of the Microcrop insurance platform smart contracts.

## Test Structure

### Contract Tests
- **`InsurancePool_test.cdc`** - Tests for policy creation, claim processing, pool management
- **`WeatherOracle_test.cdc`** - Tests for weather data submission, trigger condition detection
- **`LiquidityProvider_test.cdc`** - Tests for LP tokens, liquidity management, yield distribution

### Integration Tests
- **`Integration_test.cdc`** - End-to-end testing of cross-contract interactions
- **`Security_test.cdc`** - Security vulnerability and attack vector testing
- **`EdgeCases_test.cdc`** - Boundary conditions and edge case handling

### Test Runner
- **`TestRunner.cdc`** - Main test execution script

## Running Tests

### Prerequisites
1. Flow CLI installed and configured
2. Flow testnet emulator running
3. All contracts deployed to test environment

### Execution Commands

```bash
# Run all tests
flow test cadence/tests/TestRunner.cdc

# Run individual test suites
flow test cadence/tests/InsurancePool_test.cdc
flow test cadence/tests/WeatherOracle_test.cdc
flow test cadence/tests/LiquidityProvider_test.cdc
flow test cadence/tests/Integration_test.cdc
flow test cadence/tests/Security_test.cdc
flow test cadence/tests/EdgeCases_test.cdc
```

## Test Coverage

### InsurancePool Tests
- ✅ Pool initialization and setup
- ✅ Policy creation with valid parameters
- ✅ Policy details retrieval
- ✅ Claim processing and payouts
- ✅ Invalid policy creation scenarios
- ✅ Pool statistics tracking
- ✅ Multiple policy management
- ✅ Pool capacity limits
- ✅ Liquidity operations

### WeatherOracle Tests
- ✅ Oracle initialization and setup
- ✅ Weather data submission from authorized sources
- ✅ Unauthorized submission prevention
- ✅ Drought condition detection (< 10mm in 7 days)
- ✅ Extreme heat detection (> 35°C for 3+ days)
- ✅ Flood condition detection (> 100mm in 24h)
- ✅ Extreme cold detection (< 10°C for 2+ days)
- ✅ Invalid weather data validation
- ✅ Multiple authorized sources
- ✅ Data retrieval and querying

### LiquidityProvider Tests
- ✅ Manager initialization
- ✅ Liquidity addition and LP token minting
- ✅ Multiple provider management
- ✅ Liquidity removal and token burning
- ✅ LP token pricing mechanisms
- ✅ Reward distribution to providers
- ✅ APY updates and calculations
- ✅ Invalid operation prevention
- ✅ LP token transfers
- ✅ Emergency withdrawal procedures
- ✅ Yield calculations over time

### Integration Tests
- ✅ End-to-end claim processing flow
- ✅ Liquidity pool integration with insurance
- ✅ Multiple weather station coordination
- ✅ Concurrent claim processing
- ✅ Pool capacity management
- ✅ System recovery after large claims

### Security Tests
- ✅ Unauthorized access prevention
- ✅ Reentrancy attack protection
- ✅ Pool drainage attack prevention
- ✅ Integer overflow/underflow protection
- ✅ Timestamp manipulation resistance
- ✅ Access control bypass prevention
- ✅ Liquidity provider attack prevention
- ✅ Weather data manipulation protection
- ✅ Contract upgrade safety
- ✅ Denial of service resistance

### Edge Cases Tests
- ✅ Zero value operation handling
- ✅ Extreme value boundary testing
- ✅ Timing edge cases
- ✅ Concurrent operation stress testing
- ✅ Data inconsistency handling
- ✅ Resource management under load
- ✅ Precision and rounding accuracy
- ✅ Empty and null state handling

## Test Results Interpretation

### Success Criteria
All tests should pass with the following expectations:
- **InsurancePool**: All policy and pool operations work correctly
- **WeatherOracle**: All weather conditions trigger appropriately
- **LiquidityProvider**: LP token mechanics function properly
- **Integration**: Cross-contract interactions are seamless
- **Security**: All attack vectors are properly defended
- **Edge Cases**: System handles boundary conditions gracefully

### Common Test Failures
1. **Access Control**: Ensure proper permissions are set
2. **Resource Management**: Check for resource leaks or improper destruction
3. **Precision Issues**: Verify UFix64 calculations maintain expected precision
4. **Timing Issues**: Confirm timestamp-dependent logic works across time boundaries

## Mock Dependencies

The test suite uses mock implementations for external dependencies:
- **MockUSDC**: Simulates USDC token functionality
- **Test Framework**: Provides blockchain simulation environment

## Performance Considerations

- Tests include stress testing with multiple concurrent operations
- Resource usage is monitored during test execution
- Gas optimization is validated through transaction execution

## Security Validation

Security tests specifically validate:
- **Authorization**: Only permitted accounts can perform sensitive operations
- **Input Validation**: All parameters are properly validated
- **State Consistency**: Contract state remains consistent across operations
- **Economic Security**: Financial operations cannot be exploited
- **Reentrancy Protection**: Contracts are safe from reentrancy attacks

## Contributing to Tests

When adding new functionality:
1. Add corresponding unit tests to the appropriate test file
2. Update integration tests if cross-contract behavior changes
3. Add security tests for any new attack vectors
4. Include edge case tests for boundary conditions
5. Update this README with test descriptions

## Continuous Integration

These tests should be run in CI/CD pipelines to ensure:
- All commits pass basic functionality tests
- Security regressions are caught early
- Performance doesn't degrade over time
- Edge cases continue to be handled properly