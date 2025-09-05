import FungibleToken from "FungibleToken"
import InsurancePool from "../contracts/InsurancePool.cdc"

transaction(policyId: UInt64, payoutAmount: UFix64) {
    
    let poolRef: &{InsurancePool.AdminInterface}
    let receiverRef: &{FungibleToken.Receiver}
    
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Get reference to the insurance pool
    self.poolRef = signer.storage.borrow<&{InsurancePool.AdminInterface}>(from: InsurancePool.PoolStoragePath)
            ?? panic("Could not borrow reference to insurance pool")
        
        // Get reference to signer's USDC receiver (for receiving payout)
    self.receiverRef = signer.capabilities.get<&{FungibleToken.Receiver}>(/public/USDCReceiver).borrow()
            ?? panic("Could not borrow reference to USDC receiver")
    }
    
    pre {
        payoutAmount > 0.0: "Payout amount must be positive"
    }
    
    execute {
        // Process claim and get payout vault
        if let payoutVault <- self.poolRef.processClaim(policyId: policyId, payoutAmount: payoutAmount) {
            // Deposit payout to receiver
            self.receiverRef.deposit(from: <-payoutVault)
            log("Claim processed successfully for policy ID: ".concat(policyId.toString())
                .concat(" with payout: ").concat(payoutAmount.toString()))
        } else {
            panic("Failed to process claim for policy ID: ".concat(policyId.toString()))
        }
    }
}