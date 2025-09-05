transaction(publicKey: String) {
    prepare(signer: auth(Storage, Capabilities, Contracts, Keys, Inbox, AddContract) &Account) {
        let key = PublicKey(
            publicKey: publicKey.decodeHex(),
            signatureAlgorithm: SignatureAlgorithm.ECDSA_P256
        )
        
        let account = Account(payer: signer)
        account.keys.add(
            publicKey: key,
            hashAlgorithm: HashAlgorithm.SHA3_256,
            weight: 1000.0
        )
        
        log("Created account: ".concat(account.address.toString()))
    }
}