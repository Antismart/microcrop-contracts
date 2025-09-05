import FungibleToken from "FungibleToken"
import FiatToken from "FiatToken"
import InsurancePool from "../../contracts/InsurancePool.cdc"

transaction(initialFunds: UFix64, minPoolBalance: UFix64) {
    
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Create and save insurance pool if it doesn't exist
        if signer.storage.borrow<&InsurancePool.Pool>(from: InsurancePool.PoolStoragePath) == nil {
            // Get admin resource
            let admin = signer.storage.borrow<&InsurancePool.Admin>(from: InsurancePool.AdminResourcePath)
                ?? panic("Could not borrow admin resource")
            
            // Get initial vault from signer's USDC vault
            let signerVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(from: FiatToken.VaultStoragePath)
                ?? panic("Could not borrow reference to USDC vault")
            
            let initialVault <- signerVault.withdraw(amount: initialFunds)
            
            // Create pool
            let pool <- admin.createPool(initialVault: <-initialVault, minPoolBalance: minPoolBalance)
            
            // Save pool
            signer.storage.save(<-pool, to: InsurancePool.PoolStoragePath)
            
            // Link public capability
            let poolCap = signer.capabilities.storage.issue<&{InsurancePool.PoolPublic}>(InsurancePool.PoolStoragePath)
            signer.capabilities.publish(poolCap, at: InsurancePool.PoolPublicPath)
        }
    }
    
    execute {
        log("Insurance pool setup complete with initial funds: ".concat(initialFunds.toString()))
    }
}