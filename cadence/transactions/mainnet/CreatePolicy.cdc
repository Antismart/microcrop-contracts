import FungibleToken from "FungibleToken"
import FiatToken from "FiatToken"
import InsurancePool from "../../contracts/InsurancePool.cdc"

transaction(farmerId: String, cropType: String, coverageAmount: UFix64, premium: UFix64, duration: UFix64) {
    
    let poolRef: &{InsurancePool.AdminInterface}
    let paymentVault: @{FungibleToken.Vault}
    let signerVault: auth(FungibleToken.Withdraw) &{FungibleToken.Vault}
    
    prepare(signer: auth(Storage) &Account) {
        // Get reference to the insurance pool
    self.poolRef = signer.storage.borrow<&{InsurancePool.AdminInterface}>(from: InsurancePool.PoolStoragePath)
            ?? panic("Could not borrow reference to insurance pool")
        
        // Get reference to signer's USDC vault
        self.signerVault = signer.storage.borrow<auth(FungibleToken.Withdraw) &{FungibleToken.Vault}>(from: FiatToken.VaultStoragePath)
            ?? panic("Could not borrow reference to USDC vault")
        
        // Withdraw payment from signer's vault
        self.paymentVault <- self.signerVault.withdraw(amount: premium)
    }
    
    execute {
        // Create policy with payment
        let policyId = self.poolRef.createPolicy(
            farmerId: farmerId,
            cropType: cropType,
            coverageAmount: coverageAmount,
            premium: premium,
            duration: duration,
            payment: <-self.paymentVault
        )
        
        log("Policy created successfully with ID: ".concat(policyId.toString()))
    }
}