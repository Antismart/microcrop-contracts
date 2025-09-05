import WeatherOracle from "../contracts/WeatherOracle.cdc"

transaction(authorizedSource: String) {
    
    prepare(signer: auth(Storage, Capabilities) &Account) {
        // Create and save oracle if it doesn't exist
        if signer.storage.borrow<&WeatherOracle.Oracle>(from: WeatherOracle.OracleStoragePath) == nil {
            // Get admin resource
            let admin = signer.storage.borrow<&WeatherOracle.Admin>(from: WeatherOracle.AdminResourcePath)
                ?? panic("Could not borrow admin resource")
            
            // Create oracle
            let oracle <- admin.createOracle()
            
            // Save oracle
            signer.storage.save(<-oracle, to: WeatherOracle.OracleStoragePath)
            
            // Link public capability
            let publicCap = signer.capabilities.storage.issue<&{WeatherOracle.OraclePublic}>(WeatherOracle.OracleStoragePath)
            signer.capabilities.publish(publicCap, at: WeatherOracle.OraclePublicPath)
        }
        
        // Add authorized source
    let oracleRef = signer.storage.borrow<&{WeatherOracle.AdminInterface}>(from: WeatherOracle.OracleStoragePath)
            ?? panic("Could not borrow reference to weather oracle")
        
        oracleRef.addAuthorizedSource(source: authorizedSource)
    }
    
    execute {
        log("Weather oracle setup complete with authorized source: ".concat(authorizedSource))
    }
}