import FungibleToken from "FungibleToken"
import LiquidityProvider from "../contracts/LiquidityProvider.cdc"

transaction(initialLiquidity: UFix64, rewardPoolAmount: UFix64) {
    
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Create and save liquidity manager if it doesn't exist
        if signer.storage.borrow<&LiquidityProvider.LiquidityManager>(from: LiquidityProvider.ManagerStoragePath) == nil {
            // Get admin resource
            let admin = signer.storage.borrow<&LiquidityProvider.Admin>(from: LiquidityProvider.AdminResourcePath)
                ?? panic("Could not borrow admin resource")
            
            // Get initial vault from signer's FlowToken vault  
            let signerVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(from: /storage/flowTokenVault)
                ?? panic("Could not borrow reference to FlowToken vault")
            
            let initialVault <- signerVault.withdraw(amount: initialLiquidity)
            let rewardVault <- signerVault.withdraw(amount: rewardPoolAmount)
            
            // Create manager
            let manager <- admin.createManager(initialVault: <-initialVault, rewardVault: <-rewardVault)
            
            // Save manager
            signer.storage.save(<-manager, to: LiquidityProvider.ManagerStoragePath)
            
            // Link public capability
            let publicCap = signer.capabilities.storage.issue<&{LiquidityProvider.ManagerPublic}>(
                LiquidityProvider.ManagerStoragePath
            )
            signer.capabilities.publish(publicCap, at: LiquidityProvider.ManagerPublicPath)
        }
    }
    
    execute {
        log("Liquidity manager setup complete with initial liquidity: "
            .concat(initialLiquidity.toString())
            .concat(" and reward pool: ")
            .concat(rewardPoolAmount.toString()))
    }
}