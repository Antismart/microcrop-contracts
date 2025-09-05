import FungibleToken from "FungibleToken"
import Burner from "Burner"

access(all) contract InsurancePool {
    
    // Events
    access(all) event PolicyCreated(id: UInt64, farmerId: String, cropType: String, coverageAmount: UFix64, premium: UFix64)
    access(all) event ClaimProcessed(policyId: UInt64, farmerId: String, payoutAmount: UFix64, timestamp: UFix64)
    access(all) event LiquidityAdded(amount: UFix64, provider: Address, timestamp: UFix64)
    access(all) event LiquidityRemoved(amount: UFix64, provider: Address, timestamp: UFix64)
    access(all) event PoolInitialized(initialBalance: UFix64)

    // Paths
    access(all) let PoolStoragePath: StoragePath
    access(all) let PoolPublicPath: PublicPath
    access(all) let AdminResourcePath: StoragePath

    // Policy Resource
    access(all) resource Policy {
        access(all) let id: UInt64
        access(all) let farmerId: String
        access(all) let cropType: String
        access(all) let coverageAmount: UFix64
        access(all) let premium: UFix64
        access(all) let startDate: UFix64
        access(all) let endDate: UFix64
        access(all) var isActive: Bool
        access(all) var claimProcessed: Bool

        init(id: UInt64, farmerId: String, cropType: String, coverageAmount: UFix64, premium: UFix64, duration: UFix64) {
            self.id = id
            self.farmerId = farmerId
            self.cropType = cropType
            self.coverageAmount = coverageAmount
            self.premium = premium
            self.startDate = getCurrentBlock().timestamp
            self.endDate = self.startDate + duration
            self.isActive = true
            self.claimProcessed = false
        }

        access(all) fun deactivate() {
            self.isActive = false
        }

        access(all) fun processClaim(): Bool {
            pre {
                self.isActive: "Policy must be active"
                !self.claimProcessed: "Claim already processed"
                getCurrentBlock().timestamp <= self.endDate: "Policy has expired"
            }
            
            self.claimProcessed = true
            self.isActive = false
            return true
        }

        access(all) fun isExpired(): Bool {
            return getCurrentBlock().timestamp > self.endDate
        }

        access(all) fun getRemainingDays(): UFix64 {
            let currentTime = getCurrentBlock().timestamp
            if currentTime >= self.endDate {
                return 0.0
            }
            return (self.endDate - currentTime) / 86400.0 // Convert seconds to days
        }
    }

    // Pool Statistics Structure
    access(all) struct PoolStats {
        access(all) let totalFunds: UFix64
        access(all) let totalPolicies: UInt64
        access(all) let activePolicies: UInt64
        access(all) let totalCoverageAmount: UFix64
        access(all) let totalPremiumsCollected: UFix64
        access(all) let totalClaimsPaid: UFix64
        access(all) let poolUtilization: UFix64

        init(totalFunds: UFix64, totalPolicies: UInt64, activePolicies: UInt64, 
             totalCoverageAmount: UFix64, totalPremiumsCollected: UFix64, 
             totalClaimsPaid: UFix64) {
            self.totalFunds = totalFunds
            self.totalPolicies = totalPolicies
            self.activePolicies = activePolicies
            self.totalCoverageAmount = totalCoverageAmount
            self.totalPremiumsCollected = totalPremiumsCollected
            self.totalClaimsPaid = totalClaimsPaid
            self.poolUtilization = totalFunds > 0.0 ? totalCoverageAmount / totalFunds : 0.0
        }
    }

    // Pool Public Interface
    access(all) resource interface PoolPublic {
        access(all) fun getPoolStats(): PoolStats
        access(all) fun getPolicyDetails(policyId: UInt64): {String: AnyStruct}?
        access(all) fun getActivePolicyIds(): [UInt64]
        access(all) fun addLiquidity(vault: @{FungibleToken.Vault})
        access(all) fun getTotalFunds(): UFix64
        access(all) fun getActivePoliciesCount(): UInt64
    }

    // Admin Interface
    access(all) resource interface AdminInterface {
        access(all) fun createPolicy(farmerId: String, cropType: String, coverageAmount: UFix64, 
                           premium: UFix64, duration: UFix64, payment: @{FungibleToken.Vault}): UInt64
        access(all) fun processClaim(policyId: UInt64, payoutAmount: UFix64): @{FungibleToken.Vault}?
        access(all) fun removeLiquidity(amount: UFix64): @{FungibleToken.Vault}?
        access(all) fun updateMinPoolBalance(newMinimum: UFix64)
    }

    // Main Pool Resource
    access(all) resource Pool: PoolPublic, AdminInterface {
        access(all) var totalFunds: UFix64
        access(all) var totalPolicies: UInt64
        access(all) var totalPremiumsCollected: UFix64
        access(all) var totalClaimsPaid: UFix64
        access(all) var minPoolBalance: UFix64
        access(self) var activePolicies: @{UInt64: Policy}
        access(self) var vault: @{FungibleToken.Vault}
        access(self) var nextPolicyId: UInt64

        init(initialVault: @{FungibleToken.Vault}, minPoolBalance: UFix64) {
            self.totalFunds = initialVault.balance
            self.totalPolicies = 0
            self.totalPremiumsCollected = 0.0
            self.totalClaimsPaid = 0.0
            self.minPoolBalance = minPoolBalance
            self.vault <- initialVault
            self.activePolicies <- {}
            self.nextPolicyId = 1
        }

        access(all) fun createPolicy(farmerId: String, cropType: String, coverageAmount: UFix64, 
                           premium: UFix64, duration: UFix64, payment: @{FungibleToken.Vault}): UInt64 {
            pre {
                payment.balance == premium: "Payment amount must match premium"
                coverageAmount > 0.0: "Coverage amount must be positive"
                premium > 0.0: "Premium must be positive"
                duration > 0.0: "Duration must be positive"
                self.totalFunds >= coverageAmount: "Insufficient pool funds for coverage"
                // Purity: cannot call potentially impure helper in pre-conditions
            }

            // Validate crop type outside the pre block
            assert(self.isValidCropType(cropType), message: "Invalid crop type")

            let policyId = self.nextPolicyId
            let policy <- create Policy(
                id: policyId,
                farmerId: farmerId,
                cropType: cropType,
                coverageAmount: coverageAmount,
                premium: premium,
                duration: duration
            )

            // Add premium to pool
            self.vault.deposit(from: <-payment)
            self.totalFunds = self.totalFunds + premium
            self.totalPremiumsCollected = self.totalPremiumsCollected + premium
            self.totalPolicies = self.totalPolicies + 1

            // Store policy
            let oldPolicy <- self.activePolicies[policyId] <- policy
            Burner.burn(<-oldPolicy)

            self.nextPolicyId = self.nextPolicyId + 1

            emit PolicyCreated(id: policyId, farmerId: farmerId, cropType: cropType, 
                             coverageAmount: coverageAmount, premium: premium)
            
            return policyId
        }

        access(all) fun processClaim(policyId: UInt64, payoutAmount: UFix64): @{FungibleToken.Vault}? {
            pre {
                self.activePolicies.containsKey(policyId): "Policy does not exist"
                payoutAmount > 0.0: "Payout amount must be positive"
                self.vault.balance >= payoutAmount: "Insufficient pool funds"
            }

            let policyRef = &self.activePolicies[policyId] as &Policy?
                ?? panic("Policy reference failed")

            if !policyRef.processClaim() {
                return nil
            }

            // Ensure payout doesn't exceed coverage
            let actualPayout = payoutAmount <= policyRef.coverageAmount ? payoutAmount : policyRef.coverageAmount

            let payoutVault <- self.vault.withdraw(amount: actualPayout)
            self.totalFunds = self.totalFunds - actualPayout
            self.totalClaimsPaid = self.totalClaimsPaid + actualPayout

            emit ClaimProcessed(policyId: policyId, farmerId: policyRef.farmerId, 
                              payoutAmount: actualPayout, timestamp: getCurrentBlock().timestamp)

            return <-payoutVault
        }

        access(all) fun addLiquidity(vault: @{FungibleToken.Vault}) {
            pre {
                vault.balance > 0.0: "Liquidity amount must be positive"
            }

            let amount = vault.balance
            self.vault.deposit(from: <-vault)
            self.totalFunds = self.totalFunds + amount

            let ownerAddress = self.owner?.address ?? panic("Pool owner not found")
            emit LiquidityAdded(amount: amount, provider: ownerAddress, 
                              timestamp: getCurrentBlock().timestamp)
        }

        access(all) fun removeLiquidity(amount: UFix64): @{FungibleToken.Vault}? {
            pre {
                amount > 0.0: "Amount must be positive"
                self.vault.balance >= amount: "Insufficient pool balance"
                self.vault.balance - amount >= self.minPoolBalance: "Would violate minimum pool balance"
            }

            let withdrawnVault <- self.vault.withdraw(amount: amount)
            self.totalFunds = self.totalFunds - amount

            let ownerAddress = self.owner?.address ?? panic("Pool owner not found")
            emit LiquidityRemoved(amount: amount, provider: ownerAddress, 
                                timestamp: getCurrentBlock().timestamp)

            return <-withdrawnVault
        }

        access(all) fun updateMinPoolBalance(newMinimum: UFix64) {
            pre {
                self.vault.balance >= newMinimum: "Current balance is below new minimum"
            }
            self.minPoolBalance = newMinimum
        }

        access(all) fun getPoolStats(): PoolStats {
            let activePolicyCount = UInt64(self.activePolicies.length)
            var totalCoverageAmount: UFix64 = 0.0

            for policyId in self.activePolicies.keys {
                let policyRef = &self.activePolicies[policyId] as &Policy?
                if policyRef != nil && policyRef!.isActive && !policyRef!.isExpired() {
                    totalCoverageAmount = totalCoverageAmount + policyRef!.coverageAmount
                }
            }

            return PoolStats(
                totalFunds: self.totalFunds,
                totalPolicies: self.totalPolicies,
                activePolicies: activePolicyCount,
                totalCoverageAmount: totalCoverageAmount,
                totalPremiumsCollected: self.totalPremiumsCollected,
                totalClaimsPaid: self.totalClaimsPaid
            )
        }

        access(all) fun getPolicyDetails(policyId: UInt64): {String: AnyStruct}? {
            if !self.activePolicies.containsKey(policyId) {
                return nil
            }

            if let policyRef = &self.activePolicies[policyId] as &Policy? {
                return {
                    "id": policyRef.id,
                    "farmerId": policyRef.farmerId,
                    "cropType": policyRef.cropType,
                    "coverageAmount": policyRef.coverageAmount,
                    "premium": policyRef.premium,
                    "startDate": policyRef.startDate,
                    "endDate": policyRef.endDate,
                    "isActive": policyRef.isActive,
                    "claimProcessed": policyRef.claimProcessed,
                    "isExpired": policyRef.isExpired(),
                    "remainingDays": policyRef.getRemainingDays()
                }
            }
            return nil
        }

        access(all) fun getActivePolicyIds(): [UInt64] {
            let activeIds: [UInt64] = []
            for policyId in self.activePolicies.keys {
                let policyRef = &self.activePolicies[policyId] as &Policy?
                if policyRef != nil && policyRef!.isActive && !policyRef!.isExpired() {
                    activeIds.append(policyId)
                }
            }
            return activeIds
        }

        access(all) fun getTotalFunds(): UFix64 {
            return self.totalFunds
        }

        access(all) fun getActivePoliciesCount(): UInt64 {
            return UInt64(self.getActivePolicyIds().length)
        }

    access(self) view fun isValidCropType(_ cropType: String): Bool {
            let validCrops = ["maize", "rice", "wheat", "beans", "tomatoes"]
            return validCrops.contains(cropType)
        }

    // Custom destructors are no longer permitted in Cadence 1.0
    }

    // Admin Resource
    access(all) resource Admin {
        access(all) fun createPool(initialVault: @{FungibleToken.Vault}, minPoolBalance: UFix64): @Pool {
            return <-create Pool(initialVault: <-initialVault, minPoolBalance: minPoolBalance)
        }
    }

    init() {
        self.PoolStoragePath = /storage/InsurancePool
        self.PoolPublicPath = /public/InsurancePool
        self.AdminResourcePath = /storage/InsurancePoolAdmin

        // Save admin resource
        let admin <- create Admin()
        self.account.storage.save(<-admin, to: self.AdminResourcePath)

        emit PoolInitialized(initialBalance: 0.0)
    }
}