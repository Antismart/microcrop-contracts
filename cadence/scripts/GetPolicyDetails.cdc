import InsurancePool from "../contracts/InsurancePool.cdc"

pub fun main(poolAddress: Address, policyId: UInt64): {String: AnyStruct}? {
    let poolPublicRef = getAccount(poolAddress).getCapability<&InsurancePool.Pool{InsurancePool.PoolPublic}>(InsurancePool.PoolPublicPath).borrow()
    
    if let poolRef = poolPublicRef {
        return poolRef.getPolicyDetails(policyId: policyId)
    }
    
    return nil
}