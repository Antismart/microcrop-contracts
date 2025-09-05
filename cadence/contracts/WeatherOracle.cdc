access(all) contract WeatherOracle {

    // Events
    access(all) event WeatherDataSubmitted(location: String, temperature: UFix64, rainfall: UFix64, 
                                  humidity: UFix64, timestamp: UFix64, source: String)
    access(all) event TriggerConditionMet(location: String, condition: String, severity: String, 
                                 timestamp: UFix64, affectedPolicies: [UInt64])
    access(all) event OracleInitialized(admin: Address)
    access(all) event AuthorizedSourceAdded(source: String, authorizer: Address)
    access(all) event AuthorizedSourceRemoved(source: String, authorizer: Address)

    // Paths
    access(all) let OracleStoragePath: StoragePath
    access(all) let OraclePublicPath: PublicPath
    access(all) let AdminResourcePath: StoragePath

    // Weather Reading Structure
    access(all) struct WeatherReading {
        access(all) let location: String
        access(all) let temperature: UFix64
        access(all) let rainfall: UFix64
        access(all) let humidity: UFix64
        access(all) let timestamp: UFix64
        access(all) let source: String

        init(location: String, temperature: UFix64, rainfall: UFix64, 
             humidity: UFix64, source: String) {
            self.location = location
            self.temperature = temperature
            self.rainfall = rainfall
            self.humidity = humidity
            self.timestamp = getCurrentBlock().timestamp
            self.source = source
        }
    }

    // Trigger Condition Structure
    access(all) struct TriggerCondition {
        access(all) let conditionType: String
        access(all) let severity: String
        access(all) let description: String
        access(all) let triggerValue: UFix64
        access(all) let duration: UFix64
        access(all) let location: String
        access(all) let timestamp: UFix64

        init(conditionType: String, severity: String, description: String, 
             triggerValue: UFix64, duration: UFix64, location: String) {
            self.conditionType = conditionType
            self.severity = severity
            self.description = description
            self.triggerValue = triggerValue
            self.duration = duration
            self.location = location
            self.timestamp = getCurrentBlock().timestamp
        }
    }

    // Oracle Public Interface
    access(all) resource interface OraclePublic {
        access(all) fun getLatestReading(location: String): WeatherReading?
        access(all) fun getRecentReadings(location: String, hours: Int): [WeatherReading]
        access(all) fun getAllReadings(location: String): [WeatherReading]
        access(all) fun getTriggeredConditions(location: String, hours: Int): [TriggerCondition]
        access(all) fun isAuthorizedSource(source: String): Bool
        access(all) fun getSupportedLocations(): [String]
    }

    // Admin Interface
    access(all) resource interface AdminInterface {
        access(all) fun submitWeatherData(location: String, temperature: UFix64, rainfall: UFix64, 
                                humidity: UFix64, source: String)
        access(all) fun addAuthorizedSource(source: String)
        access(all) fun removeAuthorizedSource(source: String)
        access(all) fun clearOldData(location: String, beforeTimestamp: UFix64)
    }

    // Main Oracle Resource
    access(all) resource Oracle: OraclePublic, AdminInterface {
        access(self) var weatherData: {String: [WeatherReading]}
        access(self) var authorizedSources: {String: Bool}
        access(self) var triggeredConditions: {String: [TriggerCondition]}
        
        init() {
            self.weatherData = {}
            self.authorizedSources = {}
            self.triggeredConditions = {}
        }

        access(all) fun submitWeatherData(location: String, temperature: UFix64, rainfall: UFix64, 
                                humidity: UFix64, source: String) {
            pre {
                self.authorizedSources.containsKey(source): "Source not authorized"
                temperature >= 0.0: "Temperature cannot be negative"
                rainfall >= 0.0: "Rainfall cannot be negative"
                humidity >= 0.0 && humidity <= 100.0: "Humidity must be between 0 and 100"
            }

            let reading = WeatherReading(
                location: location,
                temperature: temperature,
                rainfall: rainfall,
                humidity: humidity,
                source: source
            )

            // Store reading
            if self.weatherData[location] == nil {
                self.weatherData[location] = []
            }
            self.weatherData[location]!.append(reading)

            // Check trigger conditions and emit events
            let triggeredConditions = self.checkTriggerConditions(location: location, reading: reading)
            for condition in triggeredConditions {
                self.addTriggeredCondition(condition: condition)
            }

            emit WeatherDataSubmitted(location: location, temperature: temperature, 
                                    rainfall: rainfall, humidity: humidity, 
                                    timestamp: reading.timestamp, source: source)
        }

        access(all) fun getLatestReading(location: String): WeatherReading? {
            if let readings = self.weatherData[location] {
                return readings.length > 0 ? readings[readings.length - 1] : nil
            }
            return nil
        }

        access(all) fun getRecentReadings(location: String, hours: Int): [WeatherReading] {
            if let readings = self.weatherData[location] {
                let cutoffTime = getCurrentBlock().timestamp - UFix64(hours * 3600)
                let recentReadings: [WeatherReading] = []
                
                for reading in readings {
                    if reading.timestamp >= cutoffTime {
                        recentReadings.append(reading)
                    }
                }
                return recentReadings
            }
            return []
        }

        access(all) fun getAllReadings(location: String): [WeatherReading] {
            return self.weatherData[location] ?? []
        }

        access(all) fun getTriggeredConditions(location: String, hours: Int): [TriggerCondition] {
            if let conditions = self.triggeredConditions[location] {
                let cutoffTime = getCurrentBlock().timestamp - UFix64(hours * 3600)
                let recentConditions: [TriggerCondition] = []
                
                for condition in conditions {
                    if condition.timestamp >= cutoffTime {
                        recentConditions.append(condition)
                    }
                }
                return recentConditions
            }
            return []
        }

        access(all) fun addAuthorizedSource(source: String) {
            self.authorizedSources[source] = true
            emit AuthorizedSourceAdded(source: source, authorizer: self.owner!.address)
        }

        access(all) fun removeAuthorizedSource(source: String) {
            let _ = self.authorizedSources.remove(key: source)
            emit AuthorizedSourceRemoved(source: source, authorizer: self.owner!.address)
        }

        access(all) fun isAuthorizedSource(source: String): Bool {
            return self.authorizedSources[source] ?? false
        }

        access(all) fun getSupportedLocations(): [String] {
            return self.weatherData.keys
        }

        access(all) fun clearOldData(location: String, beforeTimestamp: UFix64) {
            if let readings = self.weatherData[location] {
                let filteredReadings: [WeatherReading] = []
                for reading in readings {
                    if reading.timestamp >= beforeTimestamp {
                        filteredReadings.append(reading)
                    }
                }
                self.weatherData[location] = filteredReadings
            }

            if let conditions = self.triggeredConditions[location] {
                let filteredConditions: [TriggerCondition] = []
                for condition in conditions {
                    if condition.timestamp >= beforeTimestamp {
                        filteredConditions.append(condition)
                    }
                }
                self.triggeredConditions[location] = filteredConditions
            }
        }

        access(self) fun checkTriggerConditions(location: String, reading: WeatherReading): [TriggerCondition] {
            let conditions: [TriggerCondition] = []

            // Check drought condition (< 10mm rainfall in 7 days)
            if let droughtCondition = self.checkDroughtCondition(location: location) {
                conditions.append(droughtCondition)
            }

            // Check extreme heat (> 35°C for 3+ consecutive days)
            if let heatCondition = self.checkExtremeHeatCondition(location: location) {
                conditions.append(heatCondition)
            }

            // Check flood condition (> 100mm rainfall in 24 hours)
            if let floodCondition = self.checkFloodCondition(location: location) {
                conditions.append(floodCondition)
            }

            // Check extreme cold condition (< 10°C for 2+ consecutive days)
            if let coldCondition = self.checkExtremeColdCondition(location: location) {
                conditions.append(coldCondition)
            }

            return conditions
        }

        access(self) fun checkDroughtCondition(location: String): TriggerCondition? {
            let last7DaysReadings = self.getRecentReadings(location: location, hours: 168) // 7 days * 24 hours
            var totalRainfall: UFix64 = 0.0

            for reading in last7DaysReadings {
                totalRainfall = totalRainfall + reading.rainfall
            }

            if totalRainfall < 10.0 && last7DaysReadings.length >= 24 { // At least 1 day of data
                return TriggerCondition(
                    conditionType: "drought",
                    severity: totalRainfall < 5.0 ? "severe" : "moderate",
                    description: "Insufficient rainfall in the past 7 days",
                    triggerValue: totalRainfall,
                    duration: 168.0,
                    location: location
                )
            }
            return nil
        }

        access(self) fun checkExtremeHeatCondition(location: String): TriggerCondition? {
            let last3DaysReadings = self.getRecentReadings(location: location, hours: 72) // 3 days * 24 hours
            
            if last3DaysReadings.length < 24 { // Need at least 1 day of data
                return nil
            }

            var consecutiveHotHours = 0
            for reading in last3DaysReadings {
                if reading.temperature > 35.0 {
                    consecutiveHotHours = consecutiveHotHours + 1
                } else {
                    consecutiveHotHours = 0
                }

                if consecutiveHotHours >= 72 { // 3 days
                    let maxTemp = self.getMaxTemperature(readings: last3DaysReadings)
                    return TriggerCondition(
                        conditionType: "extreme_heat",
                        severity: maxTemp > 40.0 ? "severe" : "moderate",
                        description: "Extreme heat for 3+ consecutive days",
                        triggerValue: maxTemp,
                        duration: 72.0,
                        location: location
                    )
                }
            }
            return nil
        }

        access(self) fun checkFloodCondition(location: String): TriggerCondition? {
            let last24HoursReadings = self.getRecentReadings(location: location, hours: 24)
            var totalRainfall: UFix64 = 0.0

            for reading in last24HoursReadings {
                totalRainfall = totalRainfall + reading.rainfall
            }

            if totalRainfall > 100.0 {
                return TriggerCondition(
                    conditionType: "flood",
                    severity: totalRainfall > 200.0 ? "severe" : "moderate",
                    description: "Excessive rainfall in 24 hours",
                    triggerValue: totalRainfall,
                    duration: 24.0,
                    location: location
                )
            }
            return nil
        }

        access(self) fun checkExtremeColdCondition(location: String): TriggerCondition? {
            let last2DaysReadings = self.getRecentReadings(location: location, hours: 48) // 2 days * 24 hours
            
            if last2DaysReadings.length < 12 { // Need at least 12 hours of data
                return nil
            }

            var allCold = true
            var minTemp: UFix64 = 100.0

            for reading in last2DaysReadings {
                if reading.temperature >= 10.0 {
                    allCold = false
                    break
                }
                if reading.temperature < minTemp {
                    minTemp = reading.temperature
                }
            }

            if allCold && last2DaysReadings.length >= 48 {
                return TriggerCondition(
                    conditionType: "extreme_cold",
                    severity: minTemp < 5.0 ? "severe" : "moderate",
                    description: "Extreme cold for 2+ consecutive days",
                    triggerValue: minTemp,
                    duration: 48.0,
                    location: location
                )
            }
            return nil
        }

        access(self) fun getMaxTemperature(readings: [WeatherReading]): UFix64 {
            var maxTemp: UFix64 = 0.0
            for reading in readings {
                if reading.temperature > maxTemp {
                    maxTemp = reading.temperature
                }
            }
            return maxTemp
        }

        access(self) fun addTriggeredCondition(condition: TriggerCondition) {
            if self.triggeredConditions[condition.location] == nil {
                self.triggeredConditions[condition.location] = []
            }
            self.triggeredConditions[condition.location]!.append(condition)

            // For now, emit with empty policy array - this would be populated by integration with InsurancePool
            emit TriggerConditionMet(location: condition.location, condition: condition.conditionType, 
                                   severity: condition.severity, timestamp: condition.timestamp, 
                                   affectedPolicies: [])
        }

    // Custom destructors are no longer permitted in Cadence 1.0
    }

    // Admin Resource
    access(all) resource Admin {
        access(all) fun createOracle(): @Oracle {
            return <-create Oracle()
        }
    }

    // Public functions
    access(all) fun getOraclePublicRef(address: Address): &{OraclePublic}? {
        return getAccount(address).capabilities.get<&{OraclePublic}>(WeatherOracle.OraclePublicPath).borrow()
    }

    init() {
        self.OracleStoragePath = /storage/WeatherOracle
        self.OraclePublicPath = /public/WeatherOracle
        self.AdminResourcePath = /storage/WeatherOracleAdmin

        // Save admin resource
        let admin <- create Admin()
        self.account.storage.save(<-admin, to: self.AdminResourcePath)

        emit OracleInitialized(admin: self.account.address)
    }
}