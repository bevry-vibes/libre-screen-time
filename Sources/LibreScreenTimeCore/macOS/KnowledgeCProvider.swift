#if os(macOS)
import Foundation

public struct KnowledgeCProvider: Sendable {
	public let home: URL

	public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
		self.home = home
	}

	public var databaseURL: URL {
		home.appendingPathComponent("Library/Application Support/Knowledge/knowledgeC.db", isDirectory: false)
	}

	public func appSamples(in interval: DateInterval) throws -> [UsageSample] {
		let snapshot = try SQLiteSnapshot(url: databaseURL)
		let objectColumns = snapshot.columns(of: "ZOBJECT")
		let sourceColumns = snapshot.columns(of: "ZSOURCE")
		guard objectColumns.contains("ZSTREAMNAME"), objectColumns.contains("ZVALUESTRING"), objectColumns.contains("ZSTARTDATE"), objectColumns.contains("ZENDDATE") else {
			return []
		}
		let hasDevice = sourceColumns.contains("ZDEVICEID")
		let deviceSelect = hasDevice ? "s.ZDEVICEID" : "NULL"
		let sourceJoin = objectColumns.contains("ZSOURCE") && sourceColumns.contains("Z_PK") ? "LEFT JOIN ZSOURCE s ON o.ZSOURCE = s.Z_PK" : ""
		let sql = """
			SELECT o.ZVALUESTRING, o.ZSTARTDATE, o.ZENDDATE, \(deviceSelect)
			FROM ZOBJECT o
			\(sourceJoin)
			WHERE o.ZSTREAMNAME = '/app/usage' AND o.ZENDDATE > ? AND o.ZSTARTDATE < ? AND o.ZVALUESTRING IS NOT NULL AND o.ZVALUESTRING != ''
			ORDER BY o.ZSTARTDATE
			"""
		var samples: [UsageSample] = []
		try snapshot.query(sql, [.real(TimeSupport.coreData(interval.start)), .real(TimeSupport.coreData(interval.end))]) { row in
			guard let bundleID = row.column(0).string, let start = row.column(1).double, let end = row.column(2).double, end > start else { return }
			let deviceID = row.column(3).string.flatMap { $0.isEmpty ? nil : $0 } ?? DeviceInfo.localID
			samples.append(UsageSample(
				kind: .application,
				identifier: bundleID,
				deviceID: deviceID,
				start: TimeSupport.date(coreData: start),
				end: TimeSupport.date(coreData: end),
				source: "knowledgec.appUsage"
			))
		}
		return samples
	}

	public func webSamples(in interval: DateInterval) throws -> [UsageSample] {
		let snapshot = try SQLiteSnapshot(url: databaseURL)
		let metadataColumns = snapshot.columns(of: "ZSTRUCTUREDMETADATA")
		guard metadataColumns.contains("Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN") else { return [] }
		let objectColumns = snapshot.columns(of: "ZOBJECT")
		let sourceColumns = snapshot.columns(of: "ZSOURCE")
		let hasDevice = sourceColumns.contains("ZDEVICEID")
		let deviceSelect = hasDevice ? "s.ZDEVICEID" : "NULL"
		let sourceJoin = objectColumns.contains("ZSOURCE") && sourceColumns.contains("Z_PK") ? "LEFT JOIN ZSOURCE s ON o.ZSOURCE = s.Z_PK" : ""
		let sql = """
			SELECT m.Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN, o.ZSTARTDATE, o.ZENDDATE, o.ZVALUESTRING, \(deviceSelect)
			FROM ZOBJECT o
			JOIN ZSTRUCTUREDMETADATA m ON o.ZSTRUCTUREDMETADATA = m.Z_PK
			\(sourceJoin)
			WHERE o.ZSTREAMNAME = '/app/webUsage' AND o.ZENDDATE > ? AND o.ZSTARTDATE < ?
				AND m.Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN IS NOT NULL AND m.Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN != ''
			ORDER BY o.ZSTARTDATE
			"""
		var samples: [UsageSample] = []
		try snapshot.query(sql, [.real(TimeSupport.coreData(interval.start)), .real(TimeSupport.coreData(interval.end))]) { row in
			guard let rawDomain = row.column(0).string, let start = row.column(1).double, let rawEnd = row.column(2).double, rawEnd > start else { return }
			let end = min(rawEnd, start + UsageAnalytics.maxWebsiteVisitDuration)
			let domain = UsageAnalytics.normalizeDomainFilter(rawDomain)
			guard !domain.isEmpty else { return }
			let browser = row.column(3).string
			let deviceID = row.column(4).string.flatMap { $0.isEmpty ? nil : $0 } ?? DeviceInfo.localID
			samples.append(UsageSample(
				kind: .website,
				identifier: domain,
				name: domain,
				browserID: browser,
				deviceID: deviceID,
				start: TimeSupport.date(coreData: start),
				end: TimeSupport.date(coreData: end),
				source: "knowledgec.webUsage"
			))
		}
		return samples
	}

	public func domainSuggestions(in interval: DateInterval, limit: Int = 150) throws -> [String] {
		let snapshot = try SQLiteSnapshot(url: databaseURL)
		let metadataColumns = snapshot.columns(of: "ZSTRUCTUREDMETADATA")
		guard metadataColumns.contains("Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN") else { return [] }
		let sql = """
			SELECT m.Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN, SUM(o.ZENDDATE - o.ZSTARTDATE) AS total
			FROM ZOBJECT o
			JOIN ZSTRUCTUREDMETADATA m ON o.ZSTRUCTUREDMETADATA = m.Z_PK
			WHERE o.ZSTREAMNAME = '/app/webUsage' AND o.ZENDDATE > ? AND o.ZSTARTDATE < ?
			GROUP BY m.Z_DKDIGITALHEALTHMETADATAKEY__WEBDOMAIN
			ORDER BY total DESC
			LIMIT ?
			"""
		var domains: [String] = []
		try snapshot.query(sql, [.real(TimeSupport.coreData(interval.start)), .real(TimeSupport.coreData(interval.end)), .integer(Int64(limit))]) { row in
			guard let raw = row.column(0).string else { return }
			let domain = UsageAnalytics.normalizeDomainFilter(raw)
			if !domain.isEmpty && !domains.contains(domain) { domains.append(domain) }
		}
		return domains
	}

	public func oldestUsageDate() throws -> Date? {
		let snapshot = try SQLiteSnapshot(url: databaseURL)
		var oldest: Double?
		try snapshot.query("SELECT MIN(ZSTARTDATE) FROM ZOBJECT WHERE ZSTREAMNAME IN ('/app/usage', '/app/webUsage') AND ZSTARTDATE IS NOT NULL AND ZENDDATE > ZSTARTDATE") { row in
			oldest = row.column(0).double
		}
		guard let oldest, oldest > 0 else { return nil }
		return TimeSupport.date(coreData: oldest)
	}

	public func streamCount(_ streamName: String, in interval: DateInterval? = nil) throws -> Int {
		let snapshot = try SQLiteSnapshot(url: databaseURL)
		var count = 0
		if let interval {
			try snapshot.query("SELECT COUNT(*) FROM ZOBJECT o WHERE o.ZSTREAMNAME = ? AND o.ZENDDATE > ? AND o.ZSTARTDATE < ?", [.text(streamName), .real(TimeSupport.coreData(interval.start)), .real(TimeSupport.coreData(interval.end))]) { row in
				count = Int(row.column(0).int ?? 0)
			}
		} else {
			try snapshot.query("SELECT COUNT(*) FROM ZOBJECT o WHERE o.ZSTREAMNAME = ?", [.text(streamName)]) { row in
				count = Int(row.column(0).int ?? 0)
			}
		}
		return count
	}
}
#endif
