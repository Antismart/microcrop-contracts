import Test
import BlockchainHelpers
import "InsurancePool"

pub let admin = Test.createAccount()
pub let farmer1 = Test.createAccount()
pub let farmer2 = Test.createAccount()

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
}

pub fun setup() {
    // Deploy contracts
    let err = Test.deployContract(
        name: "InsurancePool",
        path: "../contracts/InsurancePool.cdc",
        arguments: []
    )
    Test.expect(err, Test.beNil())

    let mockUSDCErr = Test.deployContract(
        name: "MockUSDC", 
        path: "./MockUSDC.cdc",
        arguments: []
    )
    Test.expect(mockUSDCErr, Test.beNil())
}

pub fun testPoolInitialization() {
    setup()

    // Create initial vault with 10000 USDC
    let initialVault <- MockUSDC.createEmptyVault()
    initialVault.deposit(from: <- MockUSDC.createEmptyVault())
    
    // Setup pool
    let txResult = Test.executeTransaction(
        "../transactions/SetupPool.cdc",
        [10000.0, 5000.0], // initialFunds, minPoolBalance
        admin
    )
    Test.expect(txResult, Test.beSucceeded())

    // Verify pool stats
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    Test.expect(poolStats, Test.beSucceeded())
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    Test.expect(stats, Test.beNil().not())
}

pub fun testPolicyCreation() {
    setup()
    
    // Setup pool first
    testPoolInitialization()
    
    // Create USDC vault for farmer
    let farmerVault <- MockUSDC.createEmptyVault()
    // Add 1000 USDC for premium payment
    
    let txResult = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER001", "maize", 50000.0, 1000.0, 2592000.0], // 30 days duration
        farmer1
    )
    
    Test.expect(txResult, Test.beSucceeded())
    
    // Verify policy was created
    let activePolicies = Test.executeScript(
        "../scripts/GetActivePolicies.cdc",
        [admin.address]
    )
    
    Test.expect(activePolicies, Test.beSucceeded())
    let policyIds = activePolicies.returnValue as! [UInt64]
    Test.expect(policyIds.length, Test.equal(1))
}

pub fun testPolicyDetails() {
    testPolicyCreation()
    
    let policyDetails = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(1)]
    )
    
    Test.expect(policyDetails, Test.beSucceeded())
    let details = policyDetails.returnValue as! {String: AnyStruct}?
    Test.expect(details, Test.beNil().not())
    
    if let policyData = details {
        Test.expect(policyData["farmerId"] as! String, Test.equal("FARMER001"))
        Test.expect(policyData["cropType"] as! String, Test.equal("maize"))
        Test.expect(policyData["coverageAmount"] as! UFix64, Test.equal(50000.0))
        Test.expect(policyData["premium"] as! UFix64, Test.equal(1000.0))
        Test.expect(policyData["isActive"] as! Bool, Test.equal(true))
        Test.expect(policyData["claimProcessed"] as! Bool, Test.equal(false))
    }
}

pub fun testClaimProcessing() {
    testPolicyCreation()
    
    // Process a claim for policy ID 1
    let txResult = Test.executeTransaction(
        "../transactions/ProcessClaim.cdc",
        [UInt64(1), 25000.0], // 50% payout
        admin
    )
    
    Test.expect(txResult, Test.beSucceeded())
    
    // Verify policy is marked as claimed
    let policyDetails = Test.executeScript(
        "../scripts/GetPolicyDetails.cdc",
        [admin.address, UInt64(1)]
    )
    
    Test.expect(policyDetails, Test.beSucceeded())
    let details = policyDetails.returnValue as! {String: AnyStruct}?
    
    if let policyData = details {
        Test.expect(policyData["claimProcessed"] as! Bool, Test.equal(true))
        Test.expect(policyData["isActive"] as! Bool, Test.equal(false))
    }
}

pub fun testInvalidPolicyCreation() {
    setup()
    testPoolInitialization()
    
    // Test invalid crop type
    let txResult1 = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER002", "invalid_crop", 50000.0, 1000.0, 2592000.0],
        farmer2
    )
    Test.expect(txResult1, Test.beFailed())
    
    // Test zero coverage amount
    let txResult2 = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER002", "maize", 0.0, 1000.0, 2592000.0],
        farmer2
    )
    Test.expect(txResult2, Test.beFailed())
    
    // Test zero premium
    let txResult3 = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER002", "maize", 50000.0, 0.0, 2592000.0],
        farmer2
    )
    Test.expect(txResult3, Test.beFailed())
}

pub fun testPoolStats() {
    testPolicyCreation()
    
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    Test.expect(poolStats, Test.beSucceeded())
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    Test.expect(stats, Test.beNil().not())
    
    if let poolData = stats {
        Test.expect(poolData.totalPolicies, Test.equal(UInt64(1)))
        Test.expect(poolData.activePolicies, Test.equal(UInt64(1)))
        Test.expect(poolData.totalPremiumsCollected, Test.equal(1000.0))
        Test.expect(poolData.totalFunds > 10000.0, Test.equal(true)) // Initial + premium
    }
}

pub fun testMultiplePolicies() {
    testPolicyCreation()
    
    // Create second policy
    let txResult = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER002", "beans", 30000.0, 800.0, 2592000.0],
        farmer2
    )
    Test.expect(txResult, Test.beSucceeded())
    
    // Verify two active policies
    let activePolicies = Test.executeScript(
        "../scripts/GetActivePolicies.cdc",
        [admin.address]
    )
    
    Test.expect(activePolicies, Test.beSucceeded())
    let policyIds = activePolicies.returnValue as! [UInt64]
    Test.expect(policyIds.length, Test.equal(2))
    
    // Check pool stats
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = stats {
        Test.expect(poolData.totalPolicies, Test.equal(UInt64(2)))
        Test.expect(poolData.activePolicies, Test.equal(UInt64(2)))
        Test.expect(poolData.totalPremiumsCollected, Test.equal(1800.0))
    }
}

pub fun testInsufficientPoolFunds() {
    setup()
    testPoolInitialization()
    
    // Try to create policy with coverage higher than pool funds
    let txResult = Test.executeTransaction(
        "../transactions/CreatePolicy.cdc",
        ["FARMER003", "maize", 20000.0, 1000.0, 2592000.0], // Coverage > pool balance
        farmer1
    )
    Test.expect(txResult, Test.beFailed())
}

pub fun testLiquidityOperations() {
    testPoolInitialization()
    
    // Add liquidity to pool
    let txResult = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [5000.0],
        admin
    )
    Test.expect(txResult, Test.beSucceeded())
    
    // Check updated pool stats
    let poolStats = Test.executeScript(
        "../scripts/GetPoolStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! InsurancePool.PoolStats?
    if let poolData = stats {
        Test.expect(poolData.totalFunds, Test.equal(15000.0)) // 10000 + 5000
    }
}

// Run all tests
pub fun main() {
    testPoolInitialization()
    testPolicyCreation()
    testPolicyDetails()
    testClaimProcessing()
    testInvalidPolicyCreation()
    testPoolStats()
    testMultiplePolicies()
    testInsufficientPoolFunds()
    testLiquidityOperations()
}