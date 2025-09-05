import InsurancePool from "../contracts/InsurancePool.cdc"

access(all) fun main(poolAddress: Address): InsurancePool.PoolStats? {
    let poolPublicRef = getAccount(poolAddress).capabilities.get<&{InsurancePool.PoolPublic}>(InsurancePool.PoolPublicPath).borrow()
    
    if let poolRef = poolPublicRef {
        return poolRef.getPoolStats()
    }
    
    return nil
}