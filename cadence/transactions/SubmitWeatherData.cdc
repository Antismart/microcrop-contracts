import WeatherOracle from "../contracts/WeatherOracle.cdc"

transaction(location: String, temperature: UFix64, rainfall: UFix64, humidity: UFix64, source: String) {
    
    let oracleRef: &{WeatherOracle.AdminInterface}
    
    prepare(signer: auth(Storage) &Account) {
        // Get reference to the weather oracle
    self.oracleRef = signer.storage.borrow<&{WeatherOracle.AdminInterface}>(from: WeatherOracle.OracleStoragePath)
            ?? panic("Could not borrow reference to weather oracle")
    }
    
    pre {
        temperature >= 0.0: "Temperature cannot be negative"
        rainfall >= 0.0: "Rainfall cannot be negative"
        humidity >= 0.0 && humidity <= 100.0: "Humidity must be between 0 and 100"
        location.length > 0: "Location cannot be empty"
        source.length > 0: "Source cannot be empty"
    }
    
    execute {
        // Submit weather data to oracle
        self.oracleRef.submitWeatherData(
            location: location,
            temperature: temperature,
            rainfall: rainfall,
            humidity: humidity,
            source: source
        )
        
        log("Weather data submitted successfully for location: ".concat(location))
    }
}