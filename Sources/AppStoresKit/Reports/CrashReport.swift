import FP
import Foundation

/// Reads Apple's App Crashes report. See
/// https://developer.apple.com/documentation/analytics-reports/app-crashes
enum CrashReport {
    /// The rows Apple made available on one day.
    struct Instance: Sendable, Equatable {
        /// The day Apple made it.
        let processedOn: ReportDay
        let counts: [CrashCount]
    }

    static func counts(in data: Data) -> Result<[CrashCount], StoreError> {
        ReportTable.parse(data).flatMap(counts)
    }

    static func counts(in table: ReportTable) -> Result<[CrashCount], StoreError> {
        flatten(
            table.column("Date"),
            table.column("App Version"),
            table.column("Device"),
            table.column("Platform Version"),
            table.column("Crashes"),
            table.column("Unique Devices")
        )
        .flatMap { date, version, device, system, crashes, devices in
            table.rows.traverse { row in
                flatten(
                    Result.fromOptional(
                        ReportDay(row.text(date)),
                        error: StoreError.report("Date is \"\(row.text(date))\", not a day")
                    ),
                    whole(row, crashes, "Crashes"),
                    whole(row, devices, "Unique Devices")
                )
                .map { day, crashes, devices in
                    CrashCount(
                        day: day,
                        version: row.text(version),
                        device: row.text(device),
                        osVersion: row.text(system),
                        crashes: crashes,
                        devices: devices
                    )
                }
            }
        }
    }

    /// The count in a column, up to a limit no real one comes near, so that any number of them
    /// can be added up.
    static func whole(
        _ row: [Substring],
        _ column: Int,
        _ name: String
    ) -> Result<Int, StoreError> {
        .fromOptional(
            Int(row.text(column)).flatMap { (0...Int(Int32.max)).contains($0) ? $0 : nil },
            error: .report("\(name) is \"\(row.text(column))\", not a whole number")
        )
    }

    /// The rows that hold for each day. Apple reports a day again as late crashes come in, and
    /// the newest instance with rows for a day replaces every earlier one for it, so rows from
    /// two instances are never added up.
    static func merged(_ instances: [Instance]) -> [CrashCount] {
        instances.sorted { $0.processedOn < $1.processedOn }
            .reduce(into: [ReportDay: [CrashCount]]()) { days, instance in
                days.merge(Dictionary(grouping: instance.counts, by: \.day)) { _, newer in newer }
            }
            .sorted { $0.key < $1.key }
            .flatMap(\.value)
    }
}
