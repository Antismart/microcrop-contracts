import Test
import BlockchainHelpers
import "InsurancePool"
import "WeatherOracle"
import "LiquidityProvider"

pub let admin = Test.createAccount()
pub let attacker = Test.createAccount()
pub let farmer1 = Test.createAccount()
pub let provider1 = Test.createAccount()

// Mock USDC contract for testing
pub contract MockUSDC {
    pub resource Vault: FungibleToken.Provider, FungibleToken.Receiver, FungibleToken.Balance {
        pub var balance: UFix64

        init(balance: UFix64) {
            self.balance = balance
        }

        pub fun withdraw(amount: UFix64): @FungibleToken.Vault {
            self.balance = self.balance - amount
            return <- create Vault(balance: amount)
        }

        pub fun deposit(from: @FungibleToken.Vault) {
            let vault <- from as! @Vault
            self.balance = self.balance + vault.balance
            destroy vault
        }
    }

    pub fun createVault(balance: UFix64): @Vault {
        return <- create Vault(balance: balance)
    }
}

pub fun setup() {
    let insuranceErr = Test.deployContract(
        name: "InsurancePool",
        path: "../contracts/InsurancePool.cdc",
        arguments: []
    )
    Test.expect(insuranceErr, Test.beNil())

    let oracleErr = Test.deployContract(
        name: "WeatherOracle",
        path: "../contracts/WeatherOracle.cdc",
        arguments: []
    )
    Test.expect(oracleErr, Test.beNil())

    let liquidityErr = Test.deployContract(
        name: "LiquidityProvider",
        path: "../contracts/LiquidityProvider.cdc",
        arguments: []
    )
    Test.expect(liquidityErr, Test.beNil())

    let mockUSDCErr = Test.deployContract(
        name: "MockUSDC",
        path: "./MockUSDC.cdc",
        arguments: []
    )
    Test.expect(mockUSDCErr, Test.beNil())
}

pub fun setupSystem() {
    setup()
    
    // Setup oracle with authorized source
    let oracleSetup = Test.executeTransaction(
        "../transactions/SetupOracle.cdc",
        ["WeatherXM_Station_001"],
        admin
    )
    Test.expect(oracleSetup, Test.beSucceeded())
    
    // Setup pool
    let poolSetup = Test.executeTransaction(
        "../transactions/SetupPool.cdc",
        [100000.0, 50000.0],
        admin
    )
    Test.expect(poolSetup, Test.beSucceeded())
}

pub fun testUnauthorizedWeatherDataSubmission() {
    setupSystem()
    
    // Test 1: Unauthorized account trying to submit weather data
    let unauthorizedSubmission = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 25.0, 10.0, 60.0, "WeatherXM_Station_001"],
        attacker // Not the admin who set up the oracle
    )
    Test.expect(unauthorizedSubmission, Test.beFailed())
    
    // Test 2: Admin submitting data from unauthorized source
    let unauthorizedSource = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 25.0, 10.0, 60.0, "FakeWeatherSource"],
        admin
    )
    Test.expect(unauthorizedSource, Test.beFailed())
    
    // Test 3: Valid submission should work
    let validSubmission = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 25.0, 10.0, 60.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(validSubmission, Test.beSucceeded())
}

pub fun testUnauthorizedPolicyOperations() {
    setupSystem()
    
    // Test 1: Non-admin trying to process claims
    let unauthorizedClaim = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 10000.0],
        attacker
    )
    Test.expect(unauthorizedClaim, Test.beFailed())
    
    // Test 2: Creating policy with insufficient payment
    let insufficientPayment = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER001", "maize", 50000.0, 1000.0, 2592000.0], // Premium 1000 but paying less
        farmer1
    )
    // This test needs to be refined based on how payment validation is implemented
}

pub fun testReentrancyAttacks() {
    setupSystem()
    
    // Create a malicious contract that tries to exploit reentrancy
    // This test simulates attempts to call claim processing multiple times
    
    // First create a valid policy
    let policyCreation = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER001", "maize", 50000.0, 2500.0, 2592000.0],
        farmer1
    )
    Test.expect(policyCreation, Test.beSucceeded())
    
    // Submit weather data to trigger eligibility
    for day in [1, 2, 3, 4, 5, 6, 7, 8] {
        let weatherSubmission = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Nairobi", 35.0, 0.5, 25.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(weatherSubmission, Test.beSucceeded())
        Test.moveTime(by: 86400.0)
    }
    
    // Process claim once (should succeed)
    let firstClaim = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 25000.0],
        admin
    )
    Test.expect(firstClaim, Test.beSucceeded())
    
    // Try to process same claim again (should fail)
    let duplicateClaim = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 25000.0],
        admin
    )
    Test.expect(duplicateClaim, Test.beFailed())
}

pub fun testPoolDrainageAttacks() {
    setupSystem()
    
    // Test 1: Try to create policy with coverage exceeding pool funds
    let oversizedPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["ATTACKER", "maize", 200000.0, 5000.0, 2592000.0], // Coverage > pool funds
        attacker
    )
    Test.expect(oversizedPolicy, Test.beFailed())
    
    // Test 2: Try to process claim with amount exceeding coverage
    // First create a valid smaller policy
    let validPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER001", "maize", 30000.0, 1500.0, 2592000.0],
        farmer1
    )
    Test.expect(validPolicy, Test.beSucceeded())
    
    // Submit trigger conditions
    let weatherData = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 35.0, 0.5, 25.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(weatherData, Test.beSucceeded())
    
    // Try to claim more than coverage amount (system should limit to coverage amount)
    let excessiveClaim = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 50000.0], // More than 30k coverage
        admin
    )
    Test.expect(excessiveClaim, Test.beSucceeded()) // Should succeed but limited to coverage
    
    // Verify payout was limited to coverage amount
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = stats {
        Test.expect(poolData.totalClaimsPaid <= 30000.0, Test.equal(true))
    }
}

pub fun testIntegerOverflowUnderflow() {
    setupSystem()
    
    // Test 1: Maximum values for policy parameters
    let maxPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_MAX", "maize", UFix64.max / 2.0, 10000.0, 31536000.0], // Very large coverage
        farmer1
    )
    Test.expect(maxPolicy, Test.beFailed()) // Should fail due to pool limits
    
    // Test 2: Minimum boundary values
    let minPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_MIN", "maize", 0.1, 0.01, 1.0], // Minimum valid values
        farmer1
    )
    // This might succeed or fail based on minimum requirements
    
    // Test 3: Weather data boundary values
    let extremeWeather = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", UFix64.max / 1000000.0, UFix64.max / 1000000.0, 100.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(extremeWeather, Test.beSucceeded()) // Should handle large values gracefully
}

pub fun testTimestampManipulation() {
    setupSystem()
    
    // Create policy with short duration
    let shortPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_TIME", "maize", 25000.0, 1250.0, 86400.0], // 1 day duration
        farmer1
    )
    Test.expect(shortPolicy, Test.beSucceeded())
    
    // Move time forward to expire policy
    Test.moveTime(by: 172800.0) // 2 days forward
    
    // Try to process claim on expired policy
    let expiredClaim = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 12500.0],
        admin
    )
    Test.expect(expiredClaim, Test.beFailed()) // Should fail due to expiry
    
    // Verify policy shows as expired
    let policyDetails = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(1)]
    )
    
    let details = policyDetails.returnValue as! {String: AnyStruct}?
    if let policy = details {
        Test.expect(policy["isExpired"] as! Bool, Test.equal(true))
    }
}

pub fun testAccessControlBypass() {
    setupSystem()
    
    // Test 1: Try to access admin functions without proper permissions
    let unauthorizedOracleAccess = Test.executeTransaction(
        "../transactions/SetupOracle.cdc",
        ["AttackerSource"],
        attacker
    )
    Test.expect(unauthorizedOracleAccess, Test.beFailed())
    
    // Test 2: Try to directly manipulate pool without going through proper channels
    // This would require trying to call admin functions from non-admin account
    
    // Test 3: Verify public functions are accessible but admin functions are not
    let publicAccess = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    Test.expect(publicAccess, Test.beSucceeded()) // Public access should work
}

pub fun testLiquidityProviderAttacks() {
    setupSystem()
    
    // Test 1: Try to add zero or negative liquidity
    let zeroLiquidity = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [0.0],
        provider1
    )
    Test.expect(zeroLiquidity, Test.beFailed())
    
    // Test 2: Valid liquidity addition
    let validLiquidity = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [10000.0],
        provider1
    )
    Test.expect(validLiquidity, Test.beSucceeded())
    
    // Test 3: Try to remove more liquidity than available
    let excessiveWithdrawal = Test.executeTransaction(
        "../transactions/RemoveLiquidity.cdc",
        [50000.0], // More than added
        provider1
    )
    Test.expect(excessiveWithdrawal, Test.beFailed())
    
    // Test 4: Try to manipulate LP token balances
    let lpTokenRef = Test.borrowFromAccount<&LiquidityProvider.LPToken>(
        provider1.address, LiquidityProvider.LPTokenStoragePath
    )
    
    if let lpToken = lpTokenRef {
        let initialBalance = lpToken.balance
        
        // Try to withdraw more than balance (should fail)
        let result = panic("This should cause a panic due to insufficient balance")
        // In real test, this would be wrapped in a try-catch mechanism
    }
}

pub fun testWeatherDataManipulation() {
    setupSystem()
    
    // Test 1: Submit invalid weather data ranges
    let invalidTemp = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", -50.0, 10.0, 60.0, "WeatherXM_Station_001"], // Impossible temperature
        admin
    )
    Test.expect(invalidTemp, Test.beFailed())
    
    let invalidHumidity = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", 25.0, 10.0, 150.0, "WeatherXM_Station_001"], // > 100% humidity
        admin
    )
    Test.expect(invalidHumidity, Test.beFailed())
    
    // Test 2: Try to submit backdated weather data
    // This would require timestamp manipulation which is handled by the blockchain
    
    // Test 3: Submit extremely high values to trigger false conditions
    let extremeRainfall = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", 25.0, 1000.0, 60.0, "WeatherXM_Station_001"], // Extreme rainfall
        admin
    )
    Test.expect(extremeRainfall, Test.beSucceeded()) // Should succeed but trigger flood condition
    
    // Verify flood condition was triggered
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oracle = oracleRef {
        let conditions = oracle.getTriggeredConditions(location: "TestLocation", hours: 24)
        var floodDetected = false
        for condition in conditions {
            if condition.conditionType == "flood" {
                floodDetected = true
                break
            }
        }
        Test.expect(floodDetected, Test.equal(true))
    }
}

pub fun testContractUpgradeability() {
    setupSystem()
    
    // Test that contracts maintain state consistency
    // Create some state first
    let policyCreation = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_UPGRADE", "maize", 30000.0, 1500.0, 2592000.0],
        farmer1
    )
    Test.expect(policyCreation, Test.beSucceeded())
    
    // Add some weather data
    let weatherData = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 28.0, 15.0, 65.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(weatherData, Test.beSucceeded())
    
    // Verify state is maintained (this would be more relevant in actual upgrade scenarios)
    let finalPoolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    Test.expect(finalPoolStats, Test.beSucceeded())
    
    let finalWeatherData = Test.executeScript(
        "../scripts/GetWeatherData.cdc",
        [admin.address, "Nairobi", 24]
    )
    Test.expect(finalWeatherData, Test.beSucceeded())
}

pub fun testDenialOfServiceAttacks() {
    setupSystem()
    
    // Test 1: Try to create many policies quickly to overwhelm system
    for i in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] {
        let rapidPolicy = Test.executeTransaction(
            "../transactions/CreatePolicy.cdc",
            ["FARMER_DOS_".concat(i.toString()), "maize", 1000.0, 100.0, 2592000.0],
            farmer1
        )
        // Should succeed up to pool capacity limits
    }
    
    // Test 2: Submit excessive weather data
    for hour in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12] {
        let rapidWeather = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["DOS_Location", 25.0, 10.0, 60.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(rapidWeather, Test.beSucceeded())
    }
    
    // Verify system still functions normally
    let healthCheck = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    Test.expect(healthCheck, Test.beSucceeded())
}

// Run all security tests
pub fun main() {
    testUnauthorizedWeatherDataSubmission()
    testUnauthorizedPolicyOperations()
    testReentrancyAttacks()
    testPoolDrainageAttacks()
    testIntegerOverflowUnderflow()
    testTimestampManipulation()
    testAccessControlBypass()
    testLiquidityProviderAttacks()
    testWeatherDataManipulation()
    testContractUpgradeability()
    testDenialOfServiceAttacks()
}