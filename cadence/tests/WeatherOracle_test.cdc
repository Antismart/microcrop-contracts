import Test
import BlockchainHelpers
import "WeatherOracle"

pub let admin = Test.createAccount()
pub let weatherSource1 = Test.createAccount()
pub let weatherSource2 = Test.createAccount()
pub let unauthorizedSource = Test.createAccount()

pub fun setup() {
    let err = Test.deployContract(
        name: "WeatherOracle",
        path: "../contracts/WeatherOracle.cdc",
        arguments: []
    )
    Test.expect(err, Test.beNil())
}

pub fun testOracleInitialization() {
    setup()
    
    // Setup oracle with authorized source
    let txResult = Test.executeTransaction(
        "../transactions/SetupOracle.cdc",
        ["WeatherXM_Station_001"],
        admin
    )
    Test.expect(txResult, Test.beSucceeded())
    
    // Verify oracle exists and has authorized source
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    Test.expect(oracleRef, Test.beNil().not())
    
    if let oracle = oracleRef {
        let isAuthorized = oracle.isAuthorizedSource(source: "WeatherXM_Station_001")
        Test.expect(isAuthorized, Test.equal(true))
    }
}

pub fun testWeatherDataSubmission() {
    testOracleInitialization()
    
    // Submit weather data
    let txResult = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 28.5, 15.2, 65.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(txResult, Test.beSucceeded())
    
    // Verify data was stored
    let weatherData = Test.executeScript(
        "../scripts/GetWeatherData.cdc",
        [admin.address, "Nairobi", 24] // Last 24 hours
    )
    
    Test.expect(weatherData, Test.beSucceeded())
    let readings = weatherData.returnValue as! [WeatherOracle.WeatherReading]
    Test.expect(readings.length, Test.equal(1))
    
    let reading = readings[0]
    Test.expect(reading.location, Test.equal("Nairobi"))
    Test.expect(reading.temperature, Test.equal(28.5))
    Test.expect(reading.rainfall, Test.equal(15.2))
    Test.expect(reading.humidity, Test.equal(65.0))
    Test.expect(reading.source, Test.equal("WeatherXM_Station_001"))
}

pub fun testUnauthorizedWeatherSubmission() {
    testOracleInitialization()
    
    // Try to submit data from unauthorized source
    let txResult = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Nairobi", 28.5, 15.2, 65.0, "UnauthorizedSource"],
        admin
    )
    Test.expect(txResult, Test.beFailed())
}

pub fun testDroughtConditionDetection() {
    testOracleInitialization()
    
    // Submit multiple low rainfall readings over 7 days
    // Day 1-7: Very low rainfall (total < 10mm)
    for day in [1, 2, 3, 4, 5, 6, 7] {
        let txResult = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Mombasa", 32.0, 1.0, 45.0, "WeatherXM_Station_001"], // 1mm rainfall each day = 7mm total
            admin
        )
        Test.expect(txResult, Test.beSucceeded())
        
        // Advance time by 1 day for realistic testing
        Test.moveTime(by: 86400.0) // 24 hours in seconds
    }
    
    // Check for triggered conditions
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oracle = oracleRef {
        let conditions = oracle.getTriggeredConditions(location: "Mombasa", hours: 168) // 7 days
        Test.expect(conditions.length > 0, Test.equal(true))
        
        // Verify drought condition was detected
        var droughtDetected = false
        for condition in conditions {
            if condition.conditionType == "drought" {
                droughtDetected = true
                Test.expect(condition.severity, Test.equal("severe")) // < 5mm is severe
                break
            }
        }
        Test.expect(droughtDetected, Test.equal(true))
    }
}

pub fun testExtremeHeatCondition() {
    testOracleInitialization()
    
    // Submit high temperature readings for 3+ consecutive days
    for hour in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24] {
        let txResult = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Turkana", 37.0, 0.0, 25.0, "WeatherXM_Station_001"], // 37°C > 35°C threshold
            admin
        )
        Test.expect(txResult, Test.beSucceeded())
        
        Test.moveTime(by: 3600.0) // 1 hour
    }
    
    // Continue for day 2
    for hour in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24] {
        let txResult = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Turkana", 38.5, 0.0, 22.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(txResult, Test.beSucceeded())
        
        Test.moveTime(by: 3600.0)
    }
    
    // Continue for day 3
    for hour in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24] {
        let txResult = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Turkana", 39.0, 0.0, 20.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(txResult, Test.beSucceeded())
        
        if hour < 24 {
            Test.moveTime(by: 3600.0)
        }
    }
    
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oracle = oracleRef {
        let conditions = oracle.getTriggeredConditions(location: "Turkana", hours: 72) // 3 days
        
        var heatDetected = false
        for condition in conditions {
            if condition.conditionType == "extreme_heat" {
                heatDetected = true
                Test.expect(condition.severity, Test.equal("moderate")) // 37-40°C is moderate
                break
            }
        }
        Test.expect(heatDetected, Test.equal(true))
    }
}

pub fun testFloodCondition() {
    testOracleInitialization()
    
    // Submit high rainfall reading (>100mm in 24h)
    let txResult = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["Kisumu", 25.0, 150.0, 95.0, "WeatherXM_Station_001"], // 150mm rainfall
        admin
    )
    Test.expect(txResult, Test.beSucceeded())
    
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oracle = oracleRef {
        let conditions = oracle.getTriggeredConditions(location: "Kisumu", hours: 24)
        
        var floodDetected = false
        for condition in conditions {
            if condition.conditionType == "flood" {
                floodDetected = true
                Test.expect(condition.severity, Test.equal("moderate")) // 100-200mm is moderate
                break
            }
        }
        Test.expect(floodDetected, Test.equal(true))
    }
}

pub fun testExtremeColdCondition() {
    testOracleInitialization()
    
    // Submit low temperature readings for 2+ consecutive days
    for hour in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24] {
        let txResult = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["MtKenya", 8.0, 5.0, 80.0, "WeatherXM_Station_001"], // 8°C < 10°C threshold
            admin
        )
        Test.expect(txResult, Test.beSucceeded())
        
        Test.moveTime(by: 3600.0)
    }
    
    // Day 2
    for hour in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24] {
        let txResult = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["MtKenya", 7.5, 3.0, 85.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(txResult, Test.beSucceeded())
        
        if hour < 24 {
            Test.moveTime(by: 3600.0)
        }
    }
    
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oracle = oracleRef {
        let conditions = oracle.getTriggeredConditions(location: "MtKenya", hours: 48) // 2 days
        
        var coldDetected = false
        for condition in conditions {
            if condition.conditionType == "extreme_cold" {
                coldDetected = true
                Test.expect(condition.severity, Test.equal("severe")) // < 5°C is severe
                break
            }
        }
        Test.expect(coldDetected, Test.equal(true))
    }
}

pub fun testInvalidWeatherData() {
    testOracleInitialization()
    
    // Test negative temperature
    let txResult1 = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", -5.0, 10.0, 50.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(txResult1, Test.beFailed())
    
    // Test negative rainfall
    let txResult2 = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", 25.0, -1.0, 50.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(txResult2, Test.beFailed())
    
    // Test invalid humidity (>100)
    let txResult3 = Test.executeTransaction(
        "../transactions/SubmitWeatherData.cdc",
        ["TestLocation", 25.0, 10.0, 105.0, "WeatherXM_Station_001"],
        admin
    )
    Test.expect(txResult3, Test.beFailed())
}

pub fun testMultipleAuthorizedSources() {
    testOracleInitialization()
    
    // Add second authorized source
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.AdminInterface}>(
        admin.address, WeatherOracle.OracleStoragePath
    )
    
    if let oracle = oracleRef {
        oracle.addAuthorizedSource(source: "WeatherXM_Station_002")
        
        // Test both sources can submit data
        let txResult1 = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Eldoret", 20.0, 25.0, 70.0, "WeatherXM_Station_001"],
            admin
        )
        Test.expect(txResult1, Test.beSucceeded())
        
        let txResult2 = Test.executeTransaction(
            "../transactions/SubmitWeatherData.cdc",
            ["Eldoret", 21.0, 30.0, 72.0, "WeatherXM_Station_002"],
            admin
        )
        Test.expect(txResult2, Test.beSucceeded())
        
        // Verify both readings are stored
        let weatherData = Test.executeScript(
            "../scripts/GetWeatherData.cdc",
            [admin.address, "Eldoret", 24]
        )
        
        let readings = weatherData.returnValue as! [WeatherOracle.WeatherReading]
        Test.expect(readings.length, Test.equal(2))
    }
}

pub fun testDataRetrieval() {
    testWeatherDataSubmission()
    
    // Test latest reading retrieval
    let oracleRef = Test.borrowFromAccount<&WeatherOracle.Oracle{WeatherOracle.OraclePublic}>(
        admin.address, WeatherOracle.OraclePublicPath
    )
    
    if let oracle = oracleRef {
        let latestReading = oracle.getLatestReading(location: "Nairobi")
        Test.expect(latestReading, Test.beNil().not())
        
        if let reading = latestReading {
            Test.expect(reading.location, Test.equal("Nairobi"))
            Test.expect(reading.temperature, Test.equal(28.5))
        }
        
        // Test supported locations
        let locations = oracle.getSupportedLocations()
        Test.expect(locations.contains("Nairobi"), Test.equal(true))
    }
}

// Run all tests
pub fun main() {
    testOracleInitialization()
    testWeatherDataSubmission()
    testUnauthorizedWeatherSubmission()
    testDroughtConditionDetection()
    testExtremeHeatCondition()
    testFloodCondition()
    testExtremeColdCondition()
    testInvalidWeatherData()
    testMultipleAuthorizedSources()
    testDataRetrieval()
}