import FungibleToken from "FungibleToken"
import LiquidityProvider from "../contracts/LiquidityProvider.cdc"

transaction(rewardAmount: UFix64) {
    
    let managerRef: &{LiquidityProvider.ManagerAdmin}
    let rewardVault: @{FungibleToken.Vault}
    let signerVault: auth(FungibleToken.Withdraw) &{FungibleToken.Vault}
    
    prepare(signer: auth(Storage) &Account) {
        // Get reference to the liquidity manager
    self.managerRef = signer.storage.borrow<&{LiquidityProvider.ManagerAdmin}>(from: LiquidityProvider.ManagerStoragePath)
            ?? panic("Could not borrow reference to liquidity manager")
        
        // Get reference to signer's USDC vault
        self.signerVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(from: /storage/USDCVault)
            ?? panic("Could not borrow reference to USDC vault")
        
        // Withdraw rewards from signer's vault
        self.rewardVault <- self.signerVault.withdraw(amount: rewardAmount)
    }
    
    pre {
        rewardAmount > 0.0: "Reward amount must be positive"
    }
    
    execute {
        // Distribute rewards to liquidity providers
        self.managerRef.distributeRewards(rewardVault: <-self.rewardVault)
        
        log("Rewards distributed successfully: ".concat(rewardAmount.toString()).concat(" USDC"))
    }
}