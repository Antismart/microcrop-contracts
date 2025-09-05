import InsurancePool from "../contracts/InsurancePool.cdc"

pub fun main(poolAddress: Address): [UInt64] {
    let poolPublicRef = getAccount(poolAddress).getCapability<&InsurancePool.Pool{InsurancePool.PoolPublic}>(InsurancePool.PoolPublicPath).borrow()
    
    if let poolRef = poolPublicRef {
        return poolRef.getActivePolicyIds()
    }
    
    return []
}