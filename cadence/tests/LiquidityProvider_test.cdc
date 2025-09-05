import Test
import BlockchainHelpers
import "LiquidityProvider"

pub let admin = Test.createAccount()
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
    let err = Test.deployContract(
        name: "LiquidityProvider",
        path: "../contracts/LiquidityProvider.cdc",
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

pub fun testManagerInitialization() {
    setup()
    
    // Create initial liquidity vault
    let initialVault <- MockUSDC.createVault(balance: 50000.0)
    let rewardVault <- MockUSDC.createVault(balance: 10000.0)
    
    // Setup liquidity manager
    let admin = Test.borrowFromAccount<&LiquidityProvider.Admin>(
        admin.address, LiquidityProvider.AdminResourcePath
    )
    Test.expect(admin, Test.beNil().not())
    
    if let adminRef = admin {
        let manager <- adminRef.createManager(initialVault: <-initialVault, rewardVault: <-rewardVault)
        
        // Save manager
        Test.getAccount(admin.address).save(<-manager, to: LiquidityProvider.ManagerStoragePath)
        Test.getAccount(admin.address).link<&LiquidityProvider.LiquidityManager{LiquidityProvider.ManagerPublic}>(
            LiquidityProvider.ManagerPublicPath, 
            target: LiquidityProvider.ManagerStoragePath
        )
    }
    
    // Verify manager stats
    let managerStats = Test.executeScript(
        "../scripts/GetLiquidityStats.cdc",
        [admin.address]
    )
    
    Test.expect(managerStats, Test.beSucceeded())
    let stats = managerStats.returnValue as! LiquidityProvider.PoolPerformance?
    Test.expect(stats, Test.beNil().not())
    
    if let poolData = stats {
        Test.expect(poolData.totalLiquidity, Test.equal(50000.0))
        Test.expect(poolData.totalLPTokens, Test.equal(0.0))
        Test.expect(poolData.activeProvidersCount, Test.equal(UInt64(0)))
    }
}

pub fun testLiquidityAddition() {
    testManagerInitialization()
    
    // Provider 1 adds liquidity
    let txResult = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [10000.0],
        provider1
    )
    Test.expect(txResult, Test.beSucceeded())
    
    // Check provider position
    let providerPosition = Test.executeScript(
        "../scripts/GetProviderPosition.cdc",
        [admin.address, provider1.address]
    )
    
    Test.expect(providerPosition, Test.beSucceeded())
    let position = providerPosition.returnValue as! LiquidityProvider.LPPosition?
    Test.expect(position, Test.beNil().not())
    
    if let positionData = position {
        Test.expect(positionData.provider, Test.equal(provider1.address))
        Test.expect(positionData.liquidityProvided, Test.equal(10000.0))
        Test.expect(positionData.lpTokenBalance > 0.0, Test.equal(true))
    }
    
    // Check updated pool stats
    let poolStats = Test.executeScript(
        "../scripts/GetLiquidityStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! LiquidityProvider.PoolPerformance?
    if let poolData = stats {
        Test.expect(poolData.totalLiquidity, Test.equal(60000.0)) // 50000 + 10000
        Test.expect(poolData.activeProvidersCount, Test.equal(UInt64(1)))
    }
}

pub fun testMultipleProvidersLiquidity() {
    testLiquidityAddition()
    
    // Provider 2 adds liquidity
    let txResult = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [5000.0],
        provider2
    )
    Test.expect(txResult, Test.beSucceeded())
    
    // Check both providers have positions
    let provider1Position = Test.executeScript(
        "../scripts/GetProviderPosition.cdc",
        [admin.address, provider1.address]
    )
    
    let provider2Position = Test.executeScript(
        "../scripts/GetProviderPosition.cdc",
        [admin.address, provider2.address]
    )
    
    Test.expect(provider1Position, Test.beSucceeded())
    Test.expect(provider2Position, Test.beSucceeded())
    
    // Check pool has 2 active providers
    let poolStats = Test.executeScript(
        "../scripts/GetLiquidityStats.cdc",
        [admin.address]
    )
    
    let stats = poolStats.returnValue as! LiquidityProvider.PoolPerformance?
    if let poolData = stats {
        Test.expect(poolData.totalLiquidity, Test.equal(65000.0)) // 50000 + 10000 + 5000
        Test.expect(poolData.activeProvidersCount, Test.equal(UInt64(2)))
        Test.expect(poolData.totalLPTokens > 0.0, Test.equal(true))
    }
}

pub fun testLiquidityRemoval() {
    testLiquidityAddition()
    
    // Get provider's LP token balance first
    let position = Test.executeScript(
        "../scripts/GetProviderPosition.cdc",
        [admin.address, provider1.address]
    )
    
    let positionData = position.returnValue as! LiquidityProvider.LPPosition?
    Test.expect(positionData, Test.beNil().not())
    
    if let lpPosition = positionData {
        let lpTokenBalance = lpPosition.lpTokenBalance
        
        // Remove half of the liquidity
        let lpTokensToRemove = lpTokenBalance / 2.0
        
        let txResult = Test.executeTransaction(
            "../transactions/RemoveLiquidity.cdc",
            [lpTokensToRemove],
            provider1
        )
        Test.expect(txResult, Test.beSucceeded())
        
        // Check updated position
        let updatedPosition = Test.executeScript(
            "../scripts/GetProviderPosition.cdc",
            [admin.address, provider1.address]
        )
        
        let newPositionData = updatedPosition.returnValue as! LiquidityProvider.LPPosition?
        if let newPosition = newPositionData {
            Test.expect(newPosition.lpTokenBalance < lpTokenBalance, Test.equal(true))
            Test.expect(newPosition.lpTokenBalance > 0.0, Test.equal(true))
        }
    }
}

pub fun testLPTokenPricing() {
    testManagerInitialization()
    
    // Check initial LP token price (should be 1.0)
    let managerRef = Test.borrowFromAccount<&LiquidityProvider.LiquidityManager{LiquidityProvider.ManagerPublic}>(
        admin.address, LiquidityProvider.ManagerPublicPath
    )
    
    if let manager = managerRef {
        let initialPrice = manager.calculateLPTokenPrice()
        Test.expect(initialPrice, Test.equal(1.0))
        
        // Estimate LP tokens for 1000 USDC
        let estimatedTokens = manager.estimateLPTokens(liquidityAmount: 1000.0)
        Test.expect(estimatedTokens, Test.equal(1000.0)) // 1:1 ratio initially
    }
}

pub fun testRewardDistribution() {
    testLiquidityAddition()
    
    // Create reward vault
    let rewardVault <- MockUSDC.createVault(balance: 1000.0) // 1000 USDC rewards
    
    let managerRef = Test.borrowFromAccount<&LiquidityProvider.LiquidityManager{LiquidityProvider.ManagerAdmin}>(
        admin.address, LiquidityProvider.ManagerStoragePath
    )
    
    if let manager = managerRef {
        // Distribute rewards
        manager.distributeRewards(rewardVault: <-rewardVault)
        
        // Check provider received rewards
        let updatedPosition = Test.executeScript(
            "../scripts/GetProviderPosition.cdc",
            [admin.address, provider1.address]
        )
        
        let positionData = updatedPosition.returnValue as! LiquidityProvider.LPPosition?
        if let position = positionData {
            Test.expect(position.accumulatedRewards > 0.0, Test.equal(true))
        }
        
        // Check pool stats show distributed rewards
        let poolStats = Test.executeScript(
            "../scripts/GetLiquidityStats.cdc",
            [admin.address]
        )
        
        let stats = poolStats.returnValue as! LiquidityProvider.PoolPerformance?
        if let poolData = stats {
            Test.expect(poolData.totalRewardsDistributed, Test.equal(1000.0))
        }
    }
}

pub fun testAPYUpdates() {
    testManagerInitialization()
    
    let managerRef = Test.borrowFromAccount<&LiquidityProvider.LiquidityManager{LiquidityProvider.ManagerAdmin}>(
        admin.address, LiquidityProvider.ManagerStoragePath
    )
    
    if let manager = managerRef {
        // Update APY to 12%
        manager.updateAPY(newAPY: 12.0)
        
        // Check updated stats
        let poolStats = Test.executeScript(
            "../scripts/GetLiquidityStats.cdc",
            [admin.address]
        )
        
        let stats = poolStats.returnValue as! LiquidityProvider.PoolPerformance?
        if let poolData = stats {
            Test.expect(poolData.averageAPY, Test.equal(12.0))
        }
    }
}

pub fun testInvalidLiquidityOperations() {
    testManagerInitialization()
    
    // Test zero liquidity addition
    let txResult1 = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [0.0],
        provider1
    )
    Test.expect(txResult1, Test.beFailed())
    
    // Test negative liquidity addition
    let txResult2 = Test.executeTransaction(
        "../transactions/AddLiquidity.cdc",
        [-100.0],
        provider1
    )
    Test.expect(txResult2, Test.beFailed())
}

pub fun testLPTokenTransfers() {
    testLiquidityAddition()
    
    // Get provider's LP token balance
    let lpTokenRef = Test.borrowFromAccount<&LiquidityProvider.LPToken>(
        provider1.address, LiquidityProvider.LPTokenStoragePath
    )
    
    Test.expect(lpTokenRef, Test.beNil().not())
    
    if let lpToken = lpTokenRef {
        let initialBalance = lpToken.balance
        Test.expect(initialBalance > 0.0, Test.equal(true))
        
        // Test withdrawal of LP tokens
        let withdrawnTokens <- lpToken.withdraw(amount: 100.0)
        Test.expect(withdrawnTokens.balance, Test.equal(100.0))
        Test.expect(lpToken.balance, Test.equal(initialBalance - 100.0))
        
        // Test deposit back
        lpToken.deposit(from: <-withdrawnTokens)
        Test.expect(lpToken.balance, Test.equal(initialBalance))
    }
}

pub fun testEmergencyWithdrawal() {
    testManagerInitialization()
    
    let managerRef = Test.borrowFromAccount<&LiquidityProvider.LiquidityManager{LiquidityProvider.ManagerAdmin}>(
        admin.address, LiquidityProvider.ManagerStoragePath
    )
    
    if let manager = managerRef {
        // Emergency withdraw 5000 USDC
        let emergencyVault <- manager.emergencyWithdraw(amount: 5000.0)
        Test.expect(emergencyVault.balance, Test.equal(5000.0))
        
        // Check pool liquidity decreased
        let poolStats = Test.executeScript(
            "../scripts/GetLiquidityStats.cdc",
            [admin.address]
        )
        
        let stats = poolStats.returnValue as! LiquidityProvider.PoolPerformance?
        if let poolData = stats {
            Test.expect(poolData.totalLiquidity, Test.equal(45000.0)) // 50000 - 5000
        }
        
        // Clean up
        destroy emergencyVault
    }
}

pub fun testYieldCalculations() {
    testLiquidityAddition()
    
    // Move time forward by 30 days to simulate yield accrual
    Test.moveTime(by: 2592000.0) // 30 days in seconds
    
    let managerRef = Test.borrowFromAccount<&LiquidityProvider.LiquidityManager{LiquidityProvider.ManagerPublic}>(
        admin.address, LiquidityProvider.ManagerPublicPath
    )
    
    if let manager = managerRef {
        // Calculate rewards for provider
        let rewards = manager.calculateRewards(address: provider1.address)
        Test.expect(rewards > 0.0, Test.equal(true))
        
        // Verify yield is reasonable (should be about 30 days worth at 8.5% APY)
        // For 10000 USDC at 8.5% APY for 30 days: ~70 USDC
        Test.expect(rewards > 50.0 && rewards < 100.0, Test.equal(true))
    }
}

pub fun testLPTokenCreation() {
    setup()
    
    // Test creating empty LP token
    let emptyLPToken <- LiquidityProvider.createEmptyLPToken(poolAddress: admin.address)
    Test.expect(emptyLPToken.balance, Test.equal(0.0))
    Test.expect(emptyLPToken.poolAddress, Test.equal(admin.address))
    
    destroy emptyLPToken
}

// Run all tests
pub fun main() {
    testManagerInitialization()
    testLiquidityAddition()
    testMultipleProvidersLiquidity()
    testLiquidityRemoval()
    testLPTokenPricing()
    testRewardDistribution()
    testAPYUpdates()
    testInvalidLiquidityOperations()
    testLPTokenTransfers()
    testEmergencyWithdrawal()
    testYieldCalculations()
    testLPTokenCreation()
}