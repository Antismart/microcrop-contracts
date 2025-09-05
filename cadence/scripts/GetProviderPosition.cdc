import LiquidityProvider from "../contracts/LiquidityProvider.cdc"

pub fun main(managerAddress: Address, providerAddress: Address): LiquidityProvider.LPPosition? {
    if let managerRef = LiquidityProvider.getManagerPublicRef(address: managerAddress) {
        return managerRef.getProviderPosition(address: providerAddress)
    }
    
    return nil
}