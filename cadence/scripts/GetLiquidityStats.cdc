import LiquidityProvider from "../contracts/LiquidityProvider.cdc"

pub fun main(managerAddress: Address): LiquidityProvider.PoolPerformance? {
    if let managerRef = LiquidityProvider.getManagerPublicRef(address: managerAddress) {
        return managerRef.getPoolPerformance()
    }
    
    return nil
}