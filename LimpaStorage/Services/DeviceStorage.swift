import Foundation

/// Capacidade total e espaço livre do aparelho.
enum DeviceStorage {
    struct Info {
        let total: Int64
        let available: Int64
        var used: Int64 { max(total - available, 0) }
        var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    }

    static func current() -> Info? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]),
              let total = values.volumeTotalCapacity,
              let available = values.volumeAvailableCapacityForImportantUsage else {
            return nil
        }
        return Info(total: Int64(total), available: available)
    }
}
