import FungibleToken from "FungibleToken"
import ViewResolver from "ViewResolver"
import Burner from "Burner"

access(all) contract LiquidityProvider {

    // Events
    access(all) event LiquidityAdded(provider: Address, amount: UFix64, lpTokensMinted: UFix64, timestamp: UFix64)
    access(all) event LiquidityRemoved(provider: Address, amount: UFix64, lpTokensBurned: UFix64, timestamp: UFix64)
    access(all) event RewardsDistributed(totalRewards: UFix64, providersCount: UInt64, timestamp: UFix64)
    access(all) event YieldCalculated(provider: Address, yield: UFix64, timestamp: UFix64)
    access(all) event ManagerInitialized(initialLiquidity: UFix64, admin: Address)

    // Paths
    access(all) let LPTokenStoragePath: StoragePath
    access(all) let LPTokenPublicPath: PublicPath
    access(all) let LPTokenReceiverPath: PublicPath
    access(all) let ManagerStoragePath: StoragePath
    access(all) let ManagerPublicPath: PublicPath
    access(all) let AdminResourcePath: StoragePath

    // Total supply tracking
    access(all) var totalLPTokenSupply: UFix64

    // LP Token Resource implementing FungibleToken interface
    access(all) resource LPToken: FungibleToken.Vault {
        access(all) var balance: UFix64
        access(all) let poolAddress: Address

        init(balance: UFix64, poolAddress: Address) {
            self.balance = balance
            self.poolAddress = poolAddress
        }

        access(FungibleToken.Withdraw) fun withdraw(amount: UFix64): @{FungibleToken.Vault} {
            pre {
                self.balance >= amount: "Insufficient LP token balance"
                amount > 0.0: "Amount must be positive"
            }
            
            self.balance = self.balance - amount
            return <-create LPToken(balance: amount, poolAddress: self.poolAddress)
        }

        access(all) fun deposit(from: @{FungibleToken.Vault}) {
            let vault <- from as! @LPToken
            self.balance = self.balance + vault.balance
            Burner.burn(<-vault)
        }

        // Provider
        access(all) view fun isAvailableToWithdraw(amount: UFix64): Bool {
            return self.balance >= amount
        }

        // ViewResolver.Resolver conformance
        access(all) view fun getViews(): [Type] { return [] }
        access(all) fun resolveView(_ view: Type): AnyStruct? { return nil }

        // Burner.Burnable callback via FT Balance/Vault
        access(contract) fun burnCallback() {
            LiquidityProvider.totalLPTokenSupply = LiquidityProvider.totalLPTokenSupply - self.balance
            self.balance = 0.0
        }

        // Implement required Vault methods that have default impls in interface
        access(all) view fun getSupportedVaultTypes(): {Type: Bool} { return {self.getType(): true} }
        access(all) view fun isSupportedVaultType(type: Type): Bool { return self.getSupportedVaultTypes()[type] ?? false }

        // Create an empty LPToken Vault
        access(all) fun createEmptyVault(): @{FungibleToken.Vault} {
            return <-create LPToken(balance: 0.0, poolAddress: self.poolAddress)
        }
    }

    // LP Position Structure
    access(all) struct LPPosition {
        access(all) let provider: Address
        access(all) let lpTokenBalance: UFix64
        access(all) let liquidityProvided: UFix64
        access(all) let joinTimestamp: UFix64
        access(all) let accumulatedRewards: UFix64
        access(all) let lastRewardTimestamp: UFix64

        init(provider: Address, lpTokenBalance: UFix64, liquidityProvided: UFix64, accumulatedRewards: UFix64, lastRewardTimestamp: UFix64) {
            self.provider = provider
            self.lpTokenBalance = lpTokenBalance
            self.liquidityProvided = liquidityProvided
            self.joinTimestamp = getCurrentBlock().timestamp
            self.accumulatedRewards = accumulatedRewards
            self.lastRewardTimestamp = lastRewardTimestamp
        }
    }

    // Pool Performance Metrics
    access(all) struct PoolPerformance {
        access(all) let totalLiquidity: UFix64
        access(all) let totalLPTokens: UFix64
        access(all) let averageAPY: UFix64
        access(all) let totalRewardsDistributed: UFix64
        access(all) let activeProvidersCount: UInt64
        access(all) let utilizationRate: UFix64

        init(totalLiquidity: UFix64, totalLPTokens: UFix64, averageAPY: UFix64, 
             totalRewardsDistributed: UFix64, activeProvidersCount: UInt64, utilizationRate: UFix64) {
            self.totalLiquidity = totalLiquidity
            self.totalLPTokens = totalLPTokens
            self.averageAPY = averageAPY
            self.totalRewardsDistributed = totalRewardsDistributed
            self.activeProvidersCount = activeProvidersCount
            self.utilizationRate = utilizationRate
        }
    }

    // Public Interface
    access(all) resource interface ManagerPublic {
        access(all) fun getTotalLiquidity(): UFix64
        access(all) fun getTotalLPTokens(): UFix64
        access(all) fun getProviderPosition(address: Address): LPPosition?
        access(all) fun getPoolPerformance(): PoolPerformance
        access(all) fun calculateLPTokenPrice(): UFix64
        access(all) fun estimateLPTokens(liquidityAmount: UFix64): UFix64
        access(all) fun estimateWithdrawalAmount(lpTokenAmount: UFix64): UFix64
    }

    // Admin Interface
    access(all) resource interface ManagerAdmin {
        access(all) fun addLiquidity(payment: @{FungibleToken.Vault}, providerAddress: Address): @LPToken
        access(all) fun removeLiquidity(lpTokens: @LPToken, providerAddress: Address): @{FungibleToken.Vault}
        access(all) fun distributeRewards(rewardVault: @{FungibleToken.Vault})
        access(all) fun updateAPY(newAPY: UFix64)
        access(all) fun emergencyWithdraw(amount: UFix64): @{FungibleToken.Vault}
    }

    // Main Liquidity Manager Resource
    access(all) resource LiquidityManager: ManagerPublic, ManagerAdmin {
        access(all) var totalLiquidity: UFix64
        access(all) var totalLPTokens: UFix64
        access(all) var totalRewardsDistributed: UFix64
        access(all) var averageAPY: UFix64
        access(self) var liquidityVault: @{FungibleToken.Vault}
        access(self) var lpPositions: {Address: LPPosition}
        access(self) var rewardPool: @{FungibleToken.Vault}

        init(initialVault: @{FungibleToken.Vault}, rewardVault: @{FungibleToken.Vault}) {
            self.totalLiquidity = initialVault.balance
            self.totalLPTokens = 0.0
            self.totalRewardsDistributed = 0.0
            self.averageAPY = 8.5 // Default 8.5% APY
            self.liquidityVault <- initialVault
            self.rewardPool <- rewardVault
            self.lpPositions = {}
        }

        access(all) fun addLiquidity(payment: @{FungibleToken.Vault}, providerAddress: Address): @LPToken {
            pre {
                payment.balance > 0.0: "Payment must be positive"
            }

            let liquidityAmount = payment.balance
            let lpTokensToMint = self.estimateLPTokens(liquidityAmount: liquidityAmount)

            // Deposit liquidity
            self.liquidityVault.deposit(from: <-payment)
            self.totalLiquidity = self.totalLiquidity + liquidityAmount
            self.totalLPTokens = self.totalLPTokens + lpTokensToMint

            // Update or create LP position
            if let existingPosition = self.lpPositions[providerAddress] {
                let updatedPosition = LPPosition(
                    provider: providerAddress,
                    lpTokenBalance: existingPosition.lpTokenBalance + lpTokensToMint,
                    liquidityProvided: existingPosition.liquidityProvided + liquidityAmount,
                    accumulatedRewards: existingPosition.accumulatedRewards,
                    lastRewardTimestamp: existingPosition.lastRewardTimestamp
                )
                self.lpPositions[providerAddress] = updatedPosition
            } else {
                let newPosition = LPPosition(
                    provider: providerAddress,
                    lpTokenBalance: lpTokensToMint,
                    liquidityProvided: liquidityAmount,
                    accumulatedRewards: 0.0,
                    lastRewardTimestamp: getCurrentBlock().timestamp
                )
                self.lpPositions[providerAddress] = newPosition
            }

            // Update total supply
            LiquidityProvider.totalLPTokenSupply = LiquidityProvider.totalLPTokenSupply + lpTokensToMint

            emit LiquidityAdded(provider: providerAddress, amount: liquidityAmount, 
                              lpTokensMinted: lpTokensToMint, timestamp: getCurrentBlock().timestamp)

            return <-create LPToken(balance: lpTokensToMint, poolAddress: self.owner!.address)
        }

        access(all) fun removeLiquidity(lpTokens: @LPToken, providerAddress: Address): @{FungibleToken.Vault} {
            pre {
                lpTokens.balance > 0.0: "LP tokens must be positive"
                self.lpPositions.containsKey(providerAddress): "Provider not found"
            }

            let lpTokenAmount = lpTokens.balance
            let withdrawalAmount = self.estimateWithdrawalAmount(lpTokenAmount: lpTokenAmount)

            // Validate sufficient liquidity
            assert(self.liquidityVault.balance >= withdrawalAmount, message: "Insufficient liquidity in pool")

            // Update position
            if let position = self.lpPositions[providerAddress] {
                assert(position.lpTokenBalance >= lpTokenAmount, message: "Insufficient LP token balance")
                
                let updatedBalance = position.lpTokenBalance - lpTokenAmount
                if updatedBalance > 0.0 {
                    let updatedPosition = LPPosition(
                        provider: providerAddress,
                        lpTokenBalance: updatedBalance,
                        liquidityProvided: position.liquidityProvided * (updatedBalance / position.lpTokenBalance),
                        accumulatedRewards: position.accumulatedRewards,
                        lastRewardTimestamp: position.lastRewardTimestamp
                    )
                    self.lpPositions[providerAddress] = updatedPosition
                } else {
                    let _ = self.lpPositions.remove(key: providerAddress)
                }
            }

            // Update totals
            self.totalLiquidity = self.totalLiquidity - withdrawalAmount
            self.totalLPTokens = self.totalLPTokens - lpTokenAmount

            // Burn LP tokens
            Burner.burn(<-lpTokens)

            let withdrawalVault <- self.liquidityVault.withdraw(amount: withdrawalAmount)

            emit LiquidityRemoved(provider: providerAddress, amount: withdrawalAmount, 
                                lpTokensBurned: lpTokenAmount, timestamp: getCurrentBlock().timestamp)

            return <-withdrawalVault
        }

        access(all) fun distributeRewards(rewardVault: @{FungibleToken.Vault}) {
            let totalRewards = rewardVault.balance
            self.rewardPool.deposit(from: <-rewardVault)

            if self.totalLPTokens == 0.0 {
                return
            }

            // Distribute rewards proportionally to LP token holdings
            for address in self.lpPositions.keys {
                if let position = self.lpPositions[address] {
                    let rewardShare = (position.lpTokenBalance / self.totalLPTokens) * totalRewards
                    let updatedPosition = LPPosition(
                        provider: position.provider,
                        lpTokenBalance: position.lpTokenBalance,
                        liquidityProvided: position.liquidityProvided,
                        accumulatedRewards: position.accumulatedRewards + rewardShare,
                        lastRewardTimestamp: getCurrentBlock().timestamp
                    )
                    self.lpPositions[address] = updatedPosition

                    emit YieldCalculated(provider: address, yield: rewardShare, 
                                       timestamp: getCurrentBlock().timestamp)
                }
            }

            self.totalRewardsDistributed = self.totalRewardsDistributed + totalRewards

            emit RewardsDistributed(totalRewards: totalRewards, 
                                  providersCount: UInt64(self.lpPositions.length), 
                                  timestamp: getCurrentBlock().timestamp)
        }

        access(all) fun calculateRewards(address: Address): UFix64 {
            if let position = self.lpPositions[address] {
                // Calculate time-based rewards
                let timeElapsed = getCurrentBlock().timestamp - position.lastRewardTimestamp
                let annualReward = position.liquidityProvided * (self.averageAPY / 100.0)
                let timeBasedReward = annualReward * (timeElapsed / 31536000.0) // seconds in a year

                return position.accumulatedRewards + timeBasedReward
            }
            return 0.0
        }

        access(all) fun claimRewards(providerAddress: Address): @{FungibleToken.Vault}? {
            if let position = self.lpPositions[providerAddress] {
                let rewardAmount = self.calculateRewards(address: providerAddress)
                
                if rewardAmount > 0.0 && self.rewardPool.balance >= rewardAmount {
                    // Reset accumulated rewards
                    let updatedPosition = LPPosition(
                        provider: position.provider,
                        lpTokenBalance: position.lpTokenBalance,
                        liquidityProvided: position.liquidityProvided,
                        accumulatedRewards: 0.0,
                        lastRewardTimestamp: getCurrentBlock().timestamp
                    )
                    self.lpPositions[providerAddress] = updatedPosition

                    return <-self.rewardPool.withdraw(amount: rewardAmount)
                }
            }
            return nil
        }

        access(all) fun updateAPY(newAPY: UFix64) {
            pre {
                newAPY >= 0.0 && newAPY <= 50.0: "APY must be between 0% and 50%"
            }
            self.averageAPY = newAPY
        }

        access(all) fun emergencyWithdraw(amount: UFix64): @{FungibleToken.Vault} {
            pre {
                self.liquidityVault.balance >= amount: "Insufficient balance for emergency withdrawal"
            }
            
            self.totalLiquidity = self.totalLiquidity - amount
            return <-self.liquidityVault.withdraw(amount: amount)
        }

        // Public view functions
        access(all) fun getTotalLiquidity(): UFix64 {
            return self.totalLiquidity
        }

        access(all) fun getTotalLPTokens(): UFix64 {
            return self.totalLPTokens
        }

        access(all) fun getProviderPosition(address: Address): LPPosition? {
            return self.lpPositions[address]
        }

        access(all) fun getPoolPerformance(): PoolPerformance {
            let utilizationRate = self.totalLiquidity > 0.0 ? 
                (self.totalLiquidity - self.liquidityVault.balance) / self.totalLiquidity * 100.0 : 0.0

            return PoolPerformance(
                totalLiquidity: self.totalLiquidity,
                totalLPTokens: self.totalLPTokens,
                averageAPY: self.averageAPY,
                totalRewardsDistributed: self.totalRewardsDistributed,
                activeProvidersCount: UInt64(self.lpPositions.length),
                utilizationRate: utilizationRate
            )
        }

        access(all) fun calculateLPTokenPrice(): UFix64 {
            if self.totalLPTokens == 0.0 {
                return 1.0 // Initial price
            }
            return self.totalLiquidity / self.totalLPTokens
        }

        access(all) fun estimateLPTokens(liquidityAmount: UFix64): UFix64 {
            if self.totalLPTokens == 0.0 {
                return liquidityAmount // 1:1 for first liquidity provider
            }
            return liquidityAmount / self.calculateLPTokenPrice()
        }

        access(all) fun estimateWithdrawalAmount(lpTokenAmount: UFix64): UFix64 {
            return lpTokenAmount * self.calculateLPTokenPrice()
        }

    // Custom destructors are no longer permitted in Cadence 1.0
    }

    // Admin Resource
    access(all) resource Admin {
        access(all) fun createManager(initialVault: @{FungibleToken.Vault}, rewardVault: @{FungibleToken.Vault}): @LiquidityManager {
            return <-create LiquidityManager(initialVault: <-initialVault, rewardVault: <-rewardVault)
        }
    }

    // Public functions
    access(all) fun createEmptyLPToken(poolAddress: Address): @LPToken {
        return <-create LPToken(balance: 0.0, poolAddress: poolAddress)
    }

    access(all) fun getManagerPublicRef(address: Address): &{ManagerPublic}? {
        let cap = getAccount(address).capabilities.get<&{ManagerPublic}>(LiquidityProvider.ManagerPublicPath)
        return cap.borrow()
    }

    init() {
        self.totalLPTokenSupply = 0.0
        
        self.LPTokenStoragePath = /storage/LPToken
        self.LPTokenPublicPath = /public/LPTokenBalance
        self.LPTokenReceiverPath = /public/LPTokenReceiver
        self.ManagerStoragePath = /storage/LiquidityManager
        self.ManagerPublicPath = /public/LiquidityManager
        self.AdminResourcePath = /storage/LiquidityProviderAdmin

        // Save admin resource
        let admin <- create Admin()
        self.account.storage.save(<-admin, to: self.AdminResourcePath)

        emit ManagerInitialized(initialLiquidity: 0.0, admin: self.account.address)
    }
}