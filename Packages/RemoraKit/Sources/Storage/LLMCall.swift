import Foundation
import GRDB

public enum LLMCallStatus: String, Codable, Sendable { case completed, failed, limit, cancelled }

/// One model call (accounting only; holds no prompt or output content).
public struct LLMCall: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var startedAt: Date
    public var durationMs: Int
    public var backend: String
    public var model: String
    public var reasoningEffort: String?
    public var jobType: String
    public var status: LLMCallStatus
    public var errorCode: String?
    public var inputTokens: Int
    public var cachedInputTokens: Int
    public var outputTokens: Int
    public var reasoningTokens: Int
    public var estCostUSD: Double?
    public var artifactTable: String?
    public var artifactID: Int64?

    public init(id: Int64? = nil, startedAt: Date, durationMs: Int, backend: String, model: String,
                reasoningEffort: String? = nil, jobType: String, status: LLMCallStatus,
                errorCode: String? = nil, inputTokens: Int = 0, cachedInputTokens: Int = 0,
                outputTokens: Int = 0, reasoningTokens: Int = 0, estCostUSD: Double? = nil,
                artifactTable: String? = nil, artifactID: Int64? = nil) {
        self.id = id; self.startedAt = startedAt; self.durationMs = durationMs
        self.backend = backend; self.model = model; self.reasoningEffort = reasoningEffort
        self.jobType = jobType; self.status = status; self.errorCode = errorCode
        self.inputTokens = inputTokens; self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens; self.reasoningTokens = reasoningTokens
        self.estCostUSD = estCostUSD; self.artifactTable = artifactTable; self.artifactID = artifactID
    }

    public var generatedBy: GeneratedBy {
        GeneratedBy(model: model, backend: backend, inputTokens: inputTokens, outputTokens: outputTokens,
                    estCostUSD: estCostUSD, at: startedAt)
    }

    public static let databaseTableName = "llm_calls"

    enum CodingKeys: String, CodingKey {
        case id, backend, model, status
        case startedAt = "started_at"
        case durationMs = "duration_ms"
        case reasoningEffort = "reasoning_effort"
        case jobType = "job_type"
        case errorCode = "error_code"
        case inputTokens = "input_tokens"
        case cachedInputTokens = "cached_input_tokens"
        case outputTokens = "output_tokens"
        case reasoningTokens = "reasoning_tokens"
        case estCostUSD = "est_cost_usd"
        case artifactTable = "artifact_table"
        case artifactID = "artifact_id"
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public enum UsageGrouping: Sendable { case day(Calendar), jobType, model }

public struct UsageTotals: Sendable, Equatable, Codable {
    public var key: String
    public var calls: Int
    public var inputTokens: Int
    public var cachedInputTokens: Int
    public var outputTokens: Int
    public var reasoningTokens: Int
    /// Sum over priced rows; nil when every row is unpriced.
    public var estCostUSD: Double?
    public var unpricedCalls: Int

    public init(key: String, calls: Int = 0, inputTokens: Int = 0, cachedInputTokens: Int = 0,
                outputTokens: Int = 0, reasoningTokens: Int = 0, estCostUSD: Double? = nil,
                unpricedCalls: Int = 0) {
        self.key = key; self.calls = calls; self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens; self.outputTokens = outputTokens
        self.reasoningTokens = reasoningTokens; self.estCostUSD = estCostUSD
        self.unpricedCalls = unpricedCalls
    }
}

/// Handle for a live `observeCalls` subscription, so callers never import GRDB. Deallocating it
/// also stops the observation.
public final class LLMCallObservation: Sendable {
    // GRDB's AnyDatabaseCancellable is a Sendable final class; cancel() is safe from any thread.
    private let cancellable: AnyDatabaseCancellable
    fileprivate init(_ cancellable: AnyDatabaseCancellable) { self.cancellable = cancellable }
    public func cancel() { cancellable.cancel() }
}

public struct LLMCallStore: Sendable {
    private let db: AppDatabase
    public init(_ db: AppDatabase) { self.db = db }

    public func insert(_ c: LLMCall) throws -> LLMCall {
        try db.writer.write { d in
            var copy = c
            try copy.insert(d)
            return copy
        }
    }

    public func setArtifact(callID: Int64, table: String, id: Int64) throws {
        try db.writer.write { d in try setArtifact(callID: callID, table: table, id: id, in: d) }
    }

    /// Inside an existing write (e.g. `DataGeneration.write`). `id` is nil when a call produced
    /// several rows of `table`.
    public func setArtifact(callID: Int64, table: String, id: Int64?, in d: Database) throws {
        try d.execute(sql: "UPDATE llm_calls SET artifact_table = ?, artifact_id = ? WHERE id = ?",
                      arguments: [table, id, callID])
    }

    public func generatedBy(callID: Int64) throws -> GeneratedBy? {
        try db.reader.read { d in try Self.generatedBy(callID: callID, in: d) }
    }

    /// nil when the call row is gone.
    public static func generatedBy(callID: Int64, in d: Database) throws -> GeneratedBy? {
        try LLMCall.fetchOne(d, key: callID)?.generatedBy
    }

    /// Rows with `since <= started_at < until` (no upper bound when nil), newest first; every row
    /// when `limit` is nil.
    public func calls(since: Date, until: Date? = nil, limit: Int?) throws -> [LLMCall] {
        try db.reader.read { d in try Self.fetchCalls(d, since: since, until: until, limit: limit) }
    }

    private static func fetchCalls(_ d: Database, since: Date, until: Date?, limit: Int?) throws -> [LLMCall] {
        // SQLite reads a negative LIMIT as no limit.
        try LLMCall.fetchAll(d, sql: """
            SELECT * FROM llm_calls WHERE started_at >= ? AND (? IS NULL OR started_at < ?)
            ORDER BY started_at DESC, id DESC LIMIT ?
            """, arguments: [since, until, until, limit ?? -1])
    }

    /// Delivers the newest `limit` calls (all when nil) since `since` now and after every change,
    /// skipping identical snapshots. Callbacks run on a background queue, never the main queue.
    public func observeCalls(since: Date, limit: Int?,
                             onChange: @escaping @Sendable ([LLMCall]) -> Void,
                             onError: @escaping @Sendable (Error) -> Void) -> LLMCallObservation {
        let observation = ValueObservation
            .tracking { d in try Self.fetchCalls(d, since: since, until: nil, limit: limit) }
            .removeDuplicates()
        let queue = DispatchQueue(label: "dev.remora.llm-call-observation")
        let c = observation.start(in: db.reader, scheduling: .async(onQueue: queue),
                                  onError: onError, onChange: onChange)
        return LLMCallObservation(c)
    }

    /// Calls with no cost that did use tokens, oldest first. Page with `afterID` (the last id seen),
    /// so rows that can never be priced do not hide the ones after them.
    public func unpricedWithTokens(limit: Int, afterID: Int64 = 0) throws -> [LLMCall] {
        try db.reader.read { d in
            try LLMCall.fetchAll(d, sql: """
                SELECT * FROM llm_calls WHERE est_cost_usd IS NULL AND input_tokens + output_tokens > 0 AND id > ?
                ORDER BY id LIMIT ?
                """, arguments: [afterID, limit])
        }
    }

    /// One transaction for the whole batch, so a live observation re-fetches once, not per row.
    /// Never overwrites a cost that is already there. Returns how many rows were updated.
    @discardableResult
    public func setCostsIfUnpriced(_ costs: [(id: Int64, usd: Double)]) throws -> Int {
        guard !costs.isEmpty else { return 0 }
        return try db.writer.write { d in
            var updated = 0
            for c in costs {
                try d.execute(sql: "UPDATE llm_calls SET est_cost_usd = ? WHERE id = ? AND est_cost_usd IS NULL",
                              arguments: [c.usd, c.id])
                updated += d.changesCount
            }
            return updated
        }
    }

    /// Rows with `since <= started_at < until` (no upper bound when nil), aggregated in Swift.
    /// `.day` sorts by key ascending; the others by total tokens descending (ties by key).
    public func totals(_ g: UsageGrouping, since: Date, until: Date? = nil) throws -> [UsageTotals] {
        let rows = try db.reader.read { d in
            try LLMCall.fetchAll(d, sql: """
                SELECT * FROM llm_calls WHERE started_at >= ? AND (? IS NULL OR started_at < ?)
                """, arguments: [since, until, until])
        }
        var byKey: [String: UsageTotals] = [:]
        for r in rows {
            let key: String
            switch g {
            case .day(let cal):
                let c = cal.dateComponents([.year, .month, .day], from: r.startedAt)
                key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            case .jobType: key = r.jobType
            case .model: key = r.model
            }
            var t = byKey[key] ?? UsageTotals(key: key)
            t.calls += 1
            t.inputTokens += r.inputTokens
            t.cachedInputTokens += r.cachedInputTokens
            t.outputTokens += r.outputTokens
            t.reasoningTokens += r.reasoningTokens
            if let cost = r.estCostUSD { t.estCostUSD = (t.estCostUSD ?? 0) + cost } else { t.unpricedCalls += 1 }
            byKey[key] = t
        }
        let all = Array(byKey.values)
        if case .day = g { return all.sorted { $0.key < $1.key } }
        return all.sorted {
            let a = $0.inputTokens + $0.outputTokens, b = $1.inputTokens + $1.outputTokens
            return a != b ? a > b : $0.key < $1.key
        }
    }
}
