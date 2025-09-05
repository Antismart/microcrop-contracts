import FungibleToken from "FungibleToken"
import LiquidityProvider from "../contracts/LiquidityProvider.cdc"

transaction(lpTokenAmount: UFix64) {
    
    let managerRef: &{LiquidityProvider.ManagerAdmin}
    let lpTokenVault: auth(FungibleToken.Withdraw) &{FungibleToken.Vault}
    let usdcReceiver: &{FungibleToken.Receiver}
    
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Get reference to the liquidity manager
    self.managerRef = signer.storage.borrow<&{LiquidityProvider.ManagerAdmin}>(from: LiquidityProvider.ManagerStoragePath)
            ?? panic("Could not borrow reference to liquidity manager")
        
        // Get reference to signer's LP token vault
    self.lpTokenVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(from: LiquidityProvider.LPTokenStoragePath)
            ?? panic("Could not borrow reference to LP token vault")
        
        // Get reference to signer's USDC receiver
    self.usdcReceiver = signer.capabilities.get<&{FungibleToken.Receiver}>(/public/USDCReceiver).borrow()
            ?? panic("Could not borrow reference to USDC receiver")
    }
    
    pre {
        lpTokenAmount > 0.0: "LP token amount must be positive"
    }
    
    execute {
        // Withdraw LP tokens from user's vault
    let lpTokensToRedeem <- self.lpTokenVault.withdraw(amount: lpTokenAmount) as! @LiquidityProvider.LPToken
        
        // Remove liquidity and get USDC back
        let usdcVault <- self.managerRef.removeLiquidity(lpTokens: <-lpTokensToRedeem, providerAddress: self.usdcReceiver.owner!.address)
        
        // Deposit USDC to receiver
        self.usdcReceiver.deposit(from: <-usdcVault)
        
        log("Liquidity removed successfully: ".concat(lpTokenAmount.toString()).concat(" LP tokens"))
    }
}