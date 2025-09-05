import Test
import BlockchainHelpers
import "InsurancePool"
import "WeatherOracle"
import "LiquidityProvider"

pub let admin = Test.createAccount()
pub let farmer1 = Test.createAccount()
pub let farmer2 = Test.createAccount()
pub let provider1 = Test.createAccount()
pub let provider2 = Test.createAccount()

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

    pub fun createEmptyVault(): @Vault {
        return <- create Vault(balance: 0.0)
    }

    pub fun createVault(balance: UFix64): @Vault {
        return <- create Vault(balance: balance)
    }
}

pub fun setup() {
    // Deploy all contracts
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

pub fun setupCompleteSystem() {
    setup()
    
    // Setup Weather Oracle
    let oracleSetup = Test.executeTransaction(
        "../transactions/SetupOracle.cdc",
        ["WeatherXM_Nairobi_001"],
        admin
    )
    Test.expect(oracleSetup, Test.beSucceeded())
    
    // Setup Insurance Pool
    let poolSetup = Test.executeTransaction(
        "../transactions/SetupPool.cdc",
        [100000.0, 50000.0], // 100k initial, 50k minimum
        admin
    )
    Test.expect(poolSetup, Test.beSucceeded())
    
    // Setup Liquidity Manager
    let liquiditySetup = Test.executeTransaction(
        "../transactions/SetupLiquidity.cdc", // We'll create this transaction
        [200000.0, 20000.0], // 200k liquidity, 20k rewards
        admin
    )
    Test.expect(liquiditySetup, Test.beSucceeded())
}

pub fun testEndToEndClaimFlow() {
    setupCompleteSystem()
    
    // Step 1: Create insurance policy
    let policyCreation = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER001", "maize", 50000.0, 2500.0, 5184000.0], // 60 days coverage
        farmer1
    )
    Test.expect(policyCreation, Test.beSucceeded())
    
    // Step 2: Submit normal weather data (no triggers)
    let normalWeather = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 25.0, 20.0, 60.0, "WeatherXM_Nairobi_001"],
        admin
    )
    Test.expect(normalWeather, Test.beSucceeded())
    
    // Step 3: Submit drought conditions over several days
    for day in [1, 2, 3, 4, 5, 6, 7, 8] {
        let droughtWeather = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Nairobi", 35.0, 0.5, 25.0, "WeatherXM_Nairobi_001"], // Very low rainfall
            admin
        )
        Test.expect(droughtWeather, Test.beSucceeded())
        
        // Advance time by 1 day
        Test.moveTime(by: 86400.0)
    }
    
    // Step 4: Check claim eligibility
    let claimCheck = Test.executeScript(
        "../scripts/CheckClaimEligibility.cdc",
        [admin.address, admin.address, UInt64(1)] // poolAddress, oracleAddress, policyId
    )
    
    Test.expect(claimCheck, Test.beSucceeded())
    let eligibility = claimCheck.returnValue as! {String: AnyStruct}?
    Test.expect(eligibility, Test.beNil().not())
    
    if let claimData = eligibility {
        Test.expect(claimData["isEligible"] as! Bool, Test.equal(true))
        Test.expect(claimData["estimatedPayout"] as! UFix64 > 0.0, Test.equal(true))
    }
    
    // Step 5: Process claim
    let claimProcessing = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 40000.0], // 80% payout for severe drought
        admin
    )
    Test.expect(claimProcessing, Test.beSucceeded())
    
    // Step 6: Verify policy is marked as claimed
    let policyDetails = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(1)]
    )
    
    let details = policyDetails.returnValue as! {String: AnyStruct}?
    if let policy = details {
        Test.expect(policy["claimProcessed"] as! Bool, Test.equal(true))
        Test.expect(policy["isActive"] as! Bool, Test.equal(false))
    }
    
    // Step 7: Check pool stats reflect the claim payout
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = stats {
        Test.expect(poolData.totalClaimsPaid, Test.equal(40000.0))
    }
}

pub fun testLiquidityPoolIntegration() {
    setupCompleteSystem()
    
    // Add liquidity providers
    let provider1Addition = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [50000.0],
        provider1
    )
    Test.expect(provider1Addition, Test.beSucceeded())
    
    let provider2Addition = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [30000.0],
        provider2
    )
    Test.expect(provider2Addition, Test.beSucceeded())
    
    // Create multiple policies to generate premium income
    for i in [1, 2, 3] {
        let policyCreation = Test.executeTransaction(
            "../transactions/CreatePolicy.cdc",
            ["FARMER00".concat(i.toString()), "beans", 25000.0, 1500.0, 5184000.0],
            farmer1 // Using same farmer for simplicity
        )
        Test.expect(policyCreation, Test.beSucceeded())
    }
    
    // Check that pool received premium payments
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = stats {
        Test.expect(poolData.totalPremiumsCollected, Test.equal(4500.0)) // 3 * 1500
        Test.expect(poolData.activePolicies, Test.equal(UInt64(3)))
    }
    
    // Simulate profit from premiums and distribute as rewards
    let rewardDistribution = Test.executeTransaction(
        "../transactions/DistributeRewards.cdc", // We'll create this
        [2000.0], // 2000 USDC in rewards
        admin
    )
    Test.expect(rewardDistribution, Test.beSucceeded())
    
    // Check providers received proportional rewards
    let provider1Position = Test.executeScript(
        "../scripts/GetProviderPosition.cdc",
        [admin.address, provider1.address]
    )
    
    let position1 = provider1Position.returnValue as! LiquidityProvider.LPPosition?
    if let pos1 = position1 {
        Test.expect(pos1.accumulatedRewards > 0.0, Test.equal(true))
        // Provider1 should get more rewards (50k vs 30k contribution)
    }
}

pub fun testMultipleWeatherStationsIntegration() {
    setupCompleteSystem()
    
    // Add multiple weather stations
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.AdminInterface}>(
        admin.address, WeatherOracle.OracleStoragePath
    )
    
    if let oracle = oracleRef {
        oracle.addAuthorizedSource(source: "WeatherXM_Mombasa_001")
        oracle.addAuthorizedSource(source: "WeatherXM_Kisumu_001")
        oracle.addAuthorizedSource(source: "WeatherXM_Eldoret_001")
    }
    
    // Submit weather data from multiple locations
    let locations = ["Nairobi", "Mombasa", "Kisumu", "Eldoret"]
    let stations = ["WeatherXM_Nairobi_001", "WeatherXM_Mombasa_001", "WeatherXM_Kisumu_001", "WeatherXM_Eldoret_001"]
    
    for i, location in locations {
        let weatherSubmission = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            [location, 28.0, 15.0, 55.0, stations[i]],
            admin
        )
        Test.expect(weatherSubmission, Test.beSucceeded())
    }
    
    // Verify all locations have data
    let oraclePublicRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oraclePublic = oraclePublicRef {
        let supportedLocations = oraclePublic.getSupportedLocations()
        Test.expect(supportedLocations.length, Test.equal(4))
        
        for location in locations {
            Test.expect(supportedLocations.contains(location), Test.equal(true))
        }
    }
}

pub fun testConcurrentClaimsProcessing() {
    setupCompleteSystem()
    
    // Create multiple policies in different locations
    let farmers = ["FARMER001", "FARMER002", "FARMER003"]
    let crops = ["maize", "beans", "tomatoes"]
    
    for i, farmer in farmers {
        let policyCreation = Test.executeTransaction(
            "../transactions/CreatePolicy.cdc",
            [farmer, crops[i], 30000.0, 2000.0, 5184000.0],
            farmer1
        )
        Test.expect(policyCreation, Test.beSucceeded())
    }
    
    // Submit extreme weather affecting multiple regions
    let extremeWeatherLocations = ["Nairobi", "Mombasa", "Kisumu"]
    
    for location in extremeWeatherLocations {
        // Submit flood conditions (>100mm rainfall in 24h)
        let floodWeather = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            [location, 22.0, 150.0, 95.0, "WeatherXM_Nairobi_001"],
            admin
        )
        Test.expect(floodWeather, Test.beSucceeded())
    }
    
    // Process multiple claims concurrently
    for policyId in [UInt64(1), UInt64(2), UInt64(3)] {
        let claimProcessing = Test.executeTransaction(
            "../transactions/ProcessClaim.cdc",
            [policyId, 18000.0], // 60% payout for flood
            admin
        )
        Test.expect(claimProcessing, Test.beSucceeded())
    }
    
    // Verify all claims were processed
    let finalPoolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = finalPoolStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = stats {
        Test.expect(poolData.totalClaimsPaid, Test.equal(54000.0)) // 3 * 18000
        Test.expect(poolData.activePolicies, Test.equal(UInt64(0))) // All claimed
    }
}

pub fun testPoolCapacityManagement() {
    setupCompleteSystem()
    
    // Test pool capacity limits
    let currentPoolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = currentPoolStats.returnValue as! InsurancePool.PoolStats?
    var availableFunds: UFix64 = 0.0
    if let poolData = stats {
        availableFunds = poolData.totalFunds
    }
    
    // Try to create policy exceeding pool capacity
    let oversizedPolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_BIG", "maize", availableFunds + 10000.0, 5000.0, 5184000.0],
        farmer1
    )
    Test.expect(oversizedPolicy, Test.beFailed())
    
    // Add more liquidity to increase capacity
    let liquidityIncrease = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [50000.0],
        provider1
    )
    Test.expect(liquidityIncrease, Test.beSucceeded())
    
    // Now the large policy should succeed
    let successfulLargePolicy = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER_BIG", "maize", availableFunds / 2.0, 5000.0, 5184000.0],
        farmer1
    )
    Test.expect(successfulLargePolicy, Test.beSucceeded())
}

pub fun testSystemRecoveryAfterLargeClaims() {
    setupCompleteSystem()
    
    // Create policies totaling significant coverage
    for i in [1, 2, 3, 4, 5] {
        let policyCreation = Test.executeTransaction(
            "../transactions/CreatePolicy.cdc",
            ["FARMER00".concat(i.toString()), "maize", 40000.0, 3000.0, 5184000.0],
            farmer1
        )
        Test.expect(policyCreation, Test.beSucceeded())
    }
    
    // Simulate catastrophic event affecting all policies
    for day in [1, 2, 3, 4, 5, 6, 7, 8] {
        let catastrophicWeather = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Nairobi", 42.0, 0.0, 15.0, "WeatherXM_Nairobi_001"], // Extreme drought
            admin
        )
        Test.expect(catastrophicWeather, Test.beSucceeded())
        Test.moveTime(by: 86400.0)
    }
    
    // Process large claims (this might drain the pool significantly)
    var totalClaimsPaid: UFix64 = 0.0
    for policyId in [UInt64(1), UInt64(2), UInt64(3)] {
        let claimProcessing = Test.executeTransaction(
            "../transactions/ProcessClaim.cdc",
            [policyId, 36000.0], // 90% payout for severe conditions
            admin
        )
        
        if claimProcessing.status == Test.ResultStatus.succeeded {
            totalClaimsPaid = totalClaimsPaid + 36000.0
        }
    }
    
    // Check remaining pool balance
    let postClaimsStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let finalStats = postClaimsStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = finalStats {
        Test.expect(poolData.totalClaimsPaid > 0.0, Test.equal(true))
        // Pool should still maintain minimum balance
        Test.expect(poolData.totalFunds >= 50000.0, Test.equal(true))
    }
    
    // Add emergency liquidity to restore capacity
    let emergencyLiquidity = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [100000.0],
        provider2
    )
    Test.expect(emergencyLiquidity, Test.beSucceeded())
}

// Run all integration tests
pub fun main() {
    testEndToEndClaimFlow()
    testLiquidityPoolIntegration()
    testMultipleWeatherStationsIntegration()
    testConcurrentClaimsProcessing()
    testPoolCapacityManagement()
    testSystemRecoveryAfterLargeClaims()
}