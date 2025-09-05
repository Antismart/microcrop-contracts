import WeatherOracle from "../contracts/WeatherOracle.cdc"

access(all) fun main(oracleAddress: Address, location: String, hours: Int): [WeatherOracle.WeatherReading] {
    if let oracleRef = WeatherOracle.getOraclePublicRef(address: oracleAddress) {
        return oracleRef.getRecentReadings(location: location, hours: hours)
    }
    
    return []
}