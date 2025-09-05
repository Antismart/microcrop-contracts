import FungibleToken from "FungibleToken"
import LiquidityProvider from "../contracts/LiquidityProvider.cdc"

transaction(amount: UFix64) {
    
    let managerRef: &{LiquidityProvider.ManagerAdmin}
    let paymentVault: @{FungibleToken.Vault}
    let signerVault: auth(FungibleToken.Withdraw) &{FungibleToken.Vault}
    let lpTokenReceiver: &{FungibleToken.Receiver}
    
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Get reference to the liquidity manager
    self.managerRef = signer.storage.borrow<&{LiquidityProvider.ManagerAdmin}>(from: LiquidityProvider.ManagerStoragePath)
            ?? panic("Could not borrow reference to liquidity manager")
        
        // Get reference to signer's USDC vault
        self.signerVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(from: /storage/USDCVault)
            ?? panic("Could not borrow reference to USDC vault")
        
        // Prepare LP token storage if not exists
        if signer.storage.borrow<&LiquidityProvider.LPToken>(from: LiquidityProvider.LPTokenStoragePath) == nil {
            let emptyLPToken <- LiquidityProvider.createEmptyLPToken(poolAddress: signer.address)
            signer.storage.save(<-emptyLPToken, to: LiquidityProvider.LPTokenStoragePath)
        }
        
        // Link LP token capabilities
    let receiverCap = signer.capabilities.storage.issue<&{FungibleToken.Receiver}>(LiquidityProvider.LPTokenStoragePath)
        signer.capabilities.publish(receiverCap, at: LiquidityProvider.LPTokenReceiverPath)
        
    let balanceCap = signer.capabilities.storage.issue<&{FungibleToken.Balance}>(LiquidityProvider.LPTokenStoragePath)
        signer.capabilities.publish(balanceCap, at: LiquidityProvider.LPTokenPublicPath)
        
        // Get LP token receiver reference
    self.lpTokenReceiver = signer.capabilities.get<&{FungibleToken.Receiver}>(LiquidityProvider.LPTokenReceiverPath).borrow()
            ?? panic("Could not borrow reference to LP token receiver")
        
        // Withdraw payment from signer's vault
        self.paymentVault <- self.signerVault.withdraw(amount: amount)
    }
    
    pre {
        amount > 0.0: "Amount must be positive"
    }
    
    execute {
        // Add liquidity and receive LP tokens
        let lpTokens <- self.managerRef.addLiquidity(payment: <-self.paymentVault, providerAddress: self.lpTokenReceiver.owner!.address)
        
        // Deposit LP tokens to receiver
        self.lpTokenReceiver.deposit(from: <-lpTokens)
        
        log("Liquidity added successfully: ".concat(amount.toString()).concat(" USDC"))
    }
}