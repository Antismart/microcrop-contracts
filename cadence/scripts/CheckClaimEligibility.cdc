import InsurancePool from "../contracts/InsurancePool.cdc"
import WeatherOracle from "../contracts/WeatherOracle.cdc"

pub struct ClaimEligibility {
    pub let policyId: UInt64
    pub let isEligible: Bool
    pub let reason: String
    pub let triggeredConditions: [WeatherOracle.TriggerCondition]
    pub let estimatedPayout: UFix64

    init(policyId: UInt64, isEligible: Bool, reason: String, 
         triggeredConditions: [WeatherOracle.TriggerCondition], estimatedPayout: UFix64) {
        self.policyId = policyId
        self.isEligible = isEligible
        self.reason = reason
        self.triggeredConditions = triggeredConditions
        self.estimatedPayout = estimatedPayout
    }
}

pub fun main(poolAddress: Address, oracleAddress: Address, policyId: UInt64): ClaimEligibility? {
    // Get pool reference
    let poolPublicRef = getAccount(poolAddress).getCapability<&InsurancePool.Pool{InsurancePool.PoolPublic}>(InsurancePool.PoolPublicPath).borrow()
        ?? return nil
    
    // Get oracle reference
    let oracleRef = WeatherOracle.getOraclePublicRef(address: oracleAddress)
        ?? return nil
    
    // Get policy details
    let policyDetails = poolPublicRef.getPolicyDetails(policyId: policyId)
        ?? return ClaimEligibility(policyId: policyId, isEligible: false, reason: "Policy not found", 
                                 triggeredConditions: [], estimatedPayout: 0.0)
    
    // Check if policy is active
    let isActive = policyDetails["isActive"] as! Bool
    let isExpired = policyDetails["isExpired"] as! Bool
    let claimProcessed = policyDetails["claimProcessed"] as! Bool
    
    if !isActive {
        return ClaimEligibility(policyId: policyId, isEligible: false, reason: "Policy is not active", 
                              triggeredConditions: [], estimatedPayout: 0.0)
    }
    
    if isExpired {
        return ClaimEligibility(policyId: policyId, isEligible: false, reason: "Policy has expired", 
                              triggeredConditions: [], estimatedPayout: 0.0)
    }
    
    if claimProcessed {
        return ClaimEligibility(policyId: policyId, isEligible: false, reason: "Claim already processed", 
                              triggeredConditions: [], estimatedPayout: 0.0)
    }
    
    // For this example, we'll assume location is derived from policy data
    // In a real implementation, this would be properly linked
    let testLocation = "Nairobi" // This should come from policy data
    
    // Get recent weather conditions (last 7 days)
    let recentConditions = oracleRef.getTriggeredConditions(location: testLocation, hours: 168)
    
    if recentConditions.length > 0 {
        let coverageAmount = policyDetails["coverageAmount"] as! UFix64
        var estimatedPayout: UFix64 = 0.0
        
        // Calculate payout based on triggered conditions
        for condition in recentConditions {
            switch condition.conditionType {
                case "drought":
                    estimatedPayout = condition.severity == "severe" ? coverageAmount * 0.8 : coverageAmount * 0.5
                case "extreme_heat":
                    estimatedPayout = condition.severity == "severe" ? coverageAmount * 0.7 : coverageAmount * 0.4
                case "flood":
                    estimatedPayout = condition.severity == "severe" ? coverageAmount * 0.9 : coverageAmount * 0.6
                case "extreme_cold":
                    estimatedPayout = condition.severity == "severe" ? coverageAmount * 0.6 : coverageAmount * 0.3
                default:
                    estimatedPayout = coverageAmount * 0.3
            }
            
            // Take the highest payout amount if multiple conditions are triggered
            if estimatedPayout > (policyDetails["coverageAmount"] as! UFix64) {
                estimatedPayout = policyDetails["coverageAmount"] as! UFix64
            }
        }
        
        return ClaimEligibility(policyId: policyId, isEligible: true, 
                              reason: "Weather conditions triggered claim eligibility", 
                              triggeredConditions: recentConditions, estimatedPayout: estimatedPayout)
    }
    
    return ClaimEligibility(policyId: policyId, isEligible: false, 
                          reason: "No triggering weather conditions found", 
                          triggeredConditions: [], estimatedPayout: 0.0)
}