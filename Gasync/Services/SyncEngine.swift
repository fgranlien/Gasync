import Foundation

struct SyncEngine: Sendable {
    let client: any GarminDataClient
    let healthStore: any HealthDataStore
    let includeHRV: Bool
    let calendar: Calendar
    let now: @Sendable () -> Date

    init(client: any GarminDataClient, healthStore: any HealthDataStore, includeHRV: Bool = true, calendar: Calendar = .current, now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.healthStore = healthStore
        self.includeHRV = includeHRV
        self.calendar = calendar
        self.now = now
    }

    func sync(days: Int) async throws -> SyncResult {
        let dayCount = max(1, min(days, 365))
        let current = now()
        let lastDay = calendar.startOfDay(for: current)
        guard let firstDay = calendar.date(byAdding: .day, value: -(dayCount - 1), to: lastDay) else {
            return SyncResult(fetchedSampleCount: 0, saveResult: HealthSaveResult(inserted: 0, updated: 0, unchanged: 0), issues: [SyncIssue(metric: "Dato", date: nil, message: "Kunne ikke beregne periode.")], completedAt: current)
        }
        let dates = (0..<dayCount).compactMap { offset -> String? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: firstDay) else { return nil }
            return dayString(from: date)
        }
        guard let startDate = dates.first, let endDate = dates.last else {
            throw GarminAPIError.invalidResponse("Kunne ikke beregne datoperiode.")
        }

        var data = GarminSyncData()
        var issues: [SyncIssue] = []

        for chunk in chunks(dates, size: 7) {
            try Task.checkCancellation()
            guard let chunkStart = chunk.first, let chunkEnd = chunk.last else { continue }
            do {
                data.dailySummaries.append(contentsOf: try await client.fetchDailySummaries(startDate: chunkStart, endDate: chunkEnd))
            } catch {
                try record(error, metric: "Daglige sammendrag", date: chunkStart, issues: &issues)
            }
        }

        for date in dates {
            try Task.checkCancellation()
            do {
                if let value = try await client.fetchSleep(date: date) {
                    data.sleep.append(value)
                }
            } catch {
                try record(error, metric: "Søvn", date: date, issues: &issues)
            }
            if includeHRV {
                do {
                    if let value = try await client.fetchHRV(date: date) {
                        data.hrv.append(value)
                    }
                } catch {
                    try record(error, metric: "HRV", date: date, issues: &issues)
                }
            }
            do {
                if let value = try await client.fetchHeartRate(date: date) {
                    data.heartRate.append(value)
                }
            } catch {
                try record(error, metric: "Puls", date: date, issues: &issues)
            }
            do {
                if let value = try await client.fetchSpO2(date: date) {
                    data.spO2.append(value)
                }
            } catch {
                try record(error, metric: "SpO2", date: date, issues: &issues)
            }
        }

        do {
            data.weights = try await client.fetchWeights(startDate: startDate, endDate: endDate)
        } catch {
            try record(error, metric: "Vekt", date: startDate, issues: &issues)
        }

        var activityStart = 0
        let activityLimit = 50
        while true {
            try Task.checkCancellation()
            do {
                let activities = try await client.fetchActivities(startDate: startDate, endDate: endDate, start: activityStart, limit: activityLimit)
                data.activities.append(contentsOf: activities)
                if activities.count < activityLimit {
                    break
                }
                activityStart += activities.count
            } catch {
                try record(error, metric: "Aktiviteter", date: startDate, issues: &issues)
                break
            }
        }

        try Task.checkCancellation()
        let samples = HealthDataMapper(calendar: calendar, now: now(), includeHRV: includeHRV).map(data)
        let saveResult = try await healthStore.save(samples)
        return SyncResult(fetchedSampleCount: samples.count, saveResult: saveResult, issues: issues, completedAt: now())
    }

    private func record(_ error: Error, metric: String, date: String?, issues: inout [SyncIssue]) throws {
        if let apiError = error as? GarminAPIError {
            switch apiError {
            case .missingAPIKey, .unauthorized, .rateLimited:
                throw apiError
            default:
                break
            }
        }
        if error is CancellationError {
            throw error
        }
        issues.append(SyncIssue(metric: metric, date: date, message: error.localizedDescription))
    }

    private func chunks(_ values: [String], size: Int) -> [[String]] {
        stride(from: 0, to: values.count, by: size).map { start in
            Array(values[start..<min(start + size, values.count)])
        }
    }

    private func dayString(from date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 1970, components.month ?? 1, components.day ?? 1)
    }
}
