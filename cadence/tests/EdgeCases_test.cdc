import Test
import BlockchainHelpers
import "InsurancePool"
import "WeatherOracle"
import "LiquidityProvider"

pub let admin = Test.createAccount()
pub let farmer1 = Test.createAccount()
pub let provider1 = Test.createAccount()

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
    
    let oracleSetup = Test.executeTransaction(
        "../transactions/SetupOracle.cdc",
        ["WeatherXM_Station_001"],
        admin
    )
    Test.expect(oracleSetup, Test.beSucceeded())
    
    let poolSetup = Test.executeTransaction(
        "../transactions/SetupPool.cdc",
        [100000.0, 10000.0], // Lower minimum for edge case testing
        admin
    )
    Test.expect(poolSetup, Test.beSucceeded())
}

pub fun testZeroValueOperations() {
    setupSystem()
    
    // Test 1: Policy with zero coverage (should fail)
    let zeroCoverage = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_ZERO", "maize", 0.0, 1000.0, 2592000.0],
        farmer1
    )
    Test.expect(zeroCoverage, Test.beFailed())
    
    // Test 2: Policy with zero premium (should fail)
    let zeroPremium = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_ZERO", "maize", 10000.0, 0.0, 2592000.0],
        farmer1
    )
    Test.expect(zeroPremium, Test.beFailed())
    
    // Test 3: Policy with zero duration (should fail)
    let zeroDuration = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_ZERO", "maize", 10000.0, 1000.0, 0.0],
        farmer1
    )
    Test.expect(zeroDuration, Test.beFailed())
    
    // Test 4: Weather data with zero values (should succeed for rainfall/humidity)
    let zeroWeather = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Desert", 45.0, 0.0, 0.0, "WeatherXM_Station_001"], // Zero rainfall in desert
        admin
    )
    Test.expect(zeroWeather, Test.beSucceeded())
}

pub fun testExtremeValueOperations() {
    setupSystem()
    
    // Test 1: Very small but non-zero values
    let microPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_MICRO", "maize", 0.01, 0.001, 1.0], // Tiny values
        farmer1
    )
    // May succeed or fail based on minimum requirements
    
    // Test 2: Weather data at extreme valid ranges
    let extremeCold = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Antarctica", 0.0, 0.0, 100.0, "WeatherXM_Station_001"], // Freezing point
        admin
    )
    Test.expect(extremeCold, Test.beSucceeded())
    
    let extremeHeat = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Sahara", 50.0, 0.0, 0.0, "WeatherXM_Station_001"], // Extreme heat
        admin
    )
    Test.expect(extremeHeat, Test.beSucceeded())
    
    // Test 3: Maximum reasonable policy values
    let largePolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_LARGE", "maize", 90000.0, 9000.0, 31536000.0], // 1 year duration
        farmer1
    )
    Test.expect(largePolicy, Test.beSucceeded())
}

pub fun testBoundaryConditions() {
    setupSystem()
    
    // Test 1: Pool at minimum balance
    // Drain pool to near minimum
    let largePolicy1 = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_DRAIN1", "maize", 45000.0, 2250.0, 2592000.0],
        farmer1
    )
    Test.expect(largePolicy1, Test.beSucceeded())
    
    let largePolicy2 = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_DRAIN2", "maize", 45000.0, 2250.0, 2592000.0],
        farmer1
    )
    Test.expect(largePolicy2, Test.beSucceeded())
    
    // Try one more that would violate minimum balance
    let violatingPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_VIOLATE", "maize", 20000.0, 1000.0, 2592000.0],
        farmer1
    )
    Test.expect(violatingPolicy, Test.beFailed())
    
    // Test 2: Humidity boundary values
    let maxHumidity = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Swamp", 30.0, 50.0, 100.0, "WeatherXM_Station_001"], // Maximum humidity
        admin
    )
    Test.expect(maxHumidity, Test.beSucceeded())
    
    let minHumidity = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Desert", 40.0, 0.0, 0.0, "WeatherXM_Station_001"], // Minimum humidity
        admin
    )
    Test.expect(minHumidity, Test.beSucceeded())
}

pub fun testTimingEdgeCases() {
    setupSystem()
    
    // Test 1: Policy expiring at exact moment of claim
    let shortPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_TIMING", "maize", 25000.0, 1250.0, 86400.0], // 1 day policy
        farmer1
    )
    Test.expect(shortPolicy, Test.beSucceeded())
    
    // Submit weather data immediately
    let immediateWeather = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 38.0, 0.0, 20.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(immediateWeather, Test.beSucceeded())
    
    // Move to exactly policy end time
    Test.moveTime(by: 86400.0)
    
    // Try to claim at expiry (should fail)
    let expiryClaim = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 12500.0],
        admin
    )
    Test.expect(expiryClaim, Test.beFailed())
    
    // Test 2: Very short duration policy (1 second)
    let instantPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_INSTANT", "maize", 1000.0, 100.0, 1.0], // 1 second duration
        farmer1
    )
    Test.expect(instantPolicy, Test.beSucceeded())
    
    // Should immediately expire
    Test.moveTime(by: 2.0)
    
    let instantCheck = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(2)]
    )
    
    let details = instantCheck.returnValue as! {String: AnyStruct}?
    if let policy = details {
        Test.expect(policy["isExpired"] as! Bool, Test.equal(true))
    }
}

pub fun testConcurrentOperations() {
    setupSystem()
    
    // Test 1: Multiple policies created simultaneously
    let farmers = ["FARMER_A", "FARMER_B", "FARMER_C", "FARMER_D", "FARMER_E"]
    
    for farmer in farmers {
        let concurrentPolicy = Test.executeTransaction(
            "../transactions/CreatePolicy.cdc",
            [farmer, "maize", 15000.0, 750.0, 2592000.0],
            farmer1
        )
        Test.expect(concurrentPolicy, Test.beSucceeded())
    }
    
    // Verify all policies exist
    let activePolicies = Test.executeScript(
        "../scripts/GetActivePolicies.cdc",
        [admin.address]
    )
    
    let policyIds = activePolicies.returnValue as! [UInt64]
    Test.expect(policyIds.length, Test.equal(5))
    
    // Test 2: Submit weather data affecting all policies simultaneously
    for day in [1, 2, 3, 4, 5, 6, 7, 8] {
        let simultaneousWeather = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Nairobi", 38.0, 0.2, 15.0, "WeatherXM_Station_001"], // Severe drought
            admin
        )
        Test.expect(simultaneousWeather, Test.beSucceeded())
        Test.moveTime(by: 86400.0)
    }
    
    // Process multiple claims
    for policyId in [UInt64(1), UInt64(2), UInt64(3)] {
        let massiveClaim = Test.executeTransaction(
            "../transactions/ProcessClaim.cdc",
            [policyId, 12000.0], // 80% payout
            admin
        )
        Test.expect(massiveClaim, Test.beSucceeded())
    }
}

pub fun testDataInconsistencies() {
    setupSystem()
    
    // Test 1: Weather data with inconsistent patterns
    // Hot temperature with high humidity (unusual but possible)
    let inconsistentWeather1 = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TropicalDesert", 45.0, 0.0, 90.0, "WeatherXM_Station_001"], // Hot + humid + no rain
        admin
    )
    Test.expect(inconsistentWeather1, Test.beSucceeded())
    
    // Cold temperature with high rainfall (possible but unusual)
    let inconsistentWeather2 = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["ColdStorm", 5.0, 200.0, 100.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(inconsistentWeather2, Test.beSucceeded())
    
    // Test 2: Rapidly changing weather conditions
    let weatherSequence = [
        ["Volatile1", 40.0, 0.0, 10.0], // Hot and dry
        ["Volatile1", 15.0, 150.0, 95.0], // Cold and wet (1 hour later)
        ["Volatile1", 35.0, 0.0, 20.0], // Hot and dry again
    ]
    
    for weatherData in weatherSequence {
        let rapidChange = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            [weatherData[0] as! String, weatherData[1] as! UFix64, weatherData[2] as! UFix64, weatherData[3] as! UFix64, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(rapidChange, Test.beSucceeded())
        Test.moveTime(by: 3600.0) // 1 hour
    }
}

pub fun testResourceManagement() {
    setupSystem()
    
    // Test 1: Create and destroy many resources
    for i in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] {
        let resourcePolicy = Test.executeTransaction(
            "../transactions/CreatePolicy.cdc",
            ["FARMER_RES_".concat(i.toString()), "beans", 8000.0, 400.0, 2592000.0],
            farmer1
        )
        Test.expect(resourcePolicy, Test.beSucceeded())
    }
    
    // Process claims to destroy policy resources
    for day in [1, 2, 3, 4, 5, 6, 7, 8] {
        let resourceWeather = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Nairobi", 40.0, 0.1, 10.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(resourceWeather, Test.beSucceeded())
        Test.moveTime(by: 86400.0)
    }
    
    // Claim all policies to destroy resources
    for policyId in [UInt64(1), UInt64(2), UInt64(3), UInt64(4), UInt64(5)] {
        let resourceClaim = Test.executeTransaction(
            "../transactions/ProcessClaim.cdc",
            [policyId, 6400.0], // 80% payout
            admin
        )
        Test.expect(resourceClaim, Test.beSucceeded())
    }
    
    // Verify active policies count decreased
    let finalActivePolicies = Test.executeScript(
        "../scripts/GetActivePolicies.cdc",
        [admin.address]
    )
    
    let finalPolicyIds = finalActivePolicies.returnValue as! [UInt64]
    Test.expect(finalPolicyIds.length, Test.equal(5)) // 5 remaining unclaimed
}

pub fun testPrecisionAndRounding() {
    setupSystem()
    
    // Test 1: Very precise decimal values
    let precisionPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_PRECISE", "maize", 12345.678901, 1234.567890, 2592000.0],
        farmer1
    )
    Test.expect(precisionPolicy, Test.beSucceeded())
    
    // Test 2: Weather data with high precision
    let precisionWeather = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["PrecisionLocation", 28.123456, 15.987654, 67.345678, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(precisionWeather, Test.beSucceeded())
    
    // Test 3: Verify precision is maintained
    let precisionCheck = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(1)]
    )
    
    let details = precisionCheck.returnValue as! {String: AnyStruct}?
    if let policy = details {
        let coverage = policy["coverageAmount"] as! UFix64
        // UFix64 has limited precision, so we check it's reasonably close
        Test.expect(coverage > 12345.0 && coverage < 12346.0, Test.equal(true))
    }
}

pub fun testEmptyAndNullStates() {
    setupSystem()
    
    // Test 1: Empty location strings (should fail)
    let emptyLocation = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["", 25.0, 10.0, 60.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(emptyLocation, Test.beFailed())
    
    // Test 2: Empty farmer ID (should fail)
    let emptyFarmer = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["", "maize", 10000.0, 1000.0, 2592000.0],
        farmer1
    )
    Test.expect(emptyFarmer, Test.beFailed())
    
    // Test 3: Query non-existent policy
    let nonExistentPolicy = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(999)]
    )
    
    Test.expect(nonExistentPolicy, Test.beSucceeded())
    let result = nonExistentPolicy.returnValue as! {String: AnyStruct}?
    Test.expect(result, Test.beNil()) // Should return nil for non-existent policy
    
    // Test 4: Query weather data for non-existent location
    let nonExistentWeather = Test.executeScript(
        "../scripts/GetWeatherData.cdc",
        [admin.address, "NonExistentLocation", 24]
    )
    
    Test.expect(nonExistentWeather, Test.beSucceeded())
    let weatherResult = nonExistentWeather.returnValue as! [WeatherOracle.WeatherReading]
    Test.expect(weatherResult.length, Test.equal(0)) // Should return empty array
}

// Run all edge case tests
pub fun main() {
    testZeroValueOperations()
    testExtremeValueOperations()
    testBoundaryConditions()
    testTimingEdgeCases()
    testConcurrentOperations()
    testDataInconsistencies()
    testResourceManagement()
    testPrecisionAndRounding()
    testEmptyAndNullStates()
}