//
//  Record.swift
//  SwiftyTiger
//
//  Created by 李阳 on 2024/4/15.
//

import Foundation

public struct DBCompatibility<Base> {
    public internal(set) var base: Base
    public init(_ base: Base) {
        self.base = base
    }
}

public protocol DBCompatible {}

public extension DBCompatible {
    var db: DBCompatibility<Self> {
        get { return DBCompatibility(self) }
    }
    static var db: DBCompatibility<Self>.Type {
        get { return DBCompatibility<Self>.self }
    }
}


public protocol DBSupport: DBCompatible {
    static var filePath: String { get }
    static var tableName: String { get }
    /// 数据定义语句
    static var dataOfDDLStatement: String { get }
}
public extension DBSupport {
    static var filePath: String {
        Tiger.cacheDirectory + "shared.sqlite"
    }
    static var tableName: String {
        return String(describing: self)
    }
}

extension DBCompatible where Self: DBSupport {
    public var ppDb: Database {
        DBManager.db(for: Self.self)
    }
    public static var ppDb: Database {
        DBManager.db(for: Self.self)
    }
}
extension Array: DBCompatible where Element: DBSupport {}

public protocol DBModel: DBSupport {
    var columnValues: KeyValuePairs<String, Binding?> { get }
    
    init?(row: [String: Binding])
}

/*
 values是关键字不能用作字段名
 create table if not exists events (rowid integer primary key autoincrement, values text);
 near "values": syntax error, Time: 0.000000s
 
 create table if not exists events (rowid integer primary key autoincrement, 'values' text); // 这样就可以执行成功
 */
open class DBRecord: DBModel {
    // 默认-1，防止随便创建一个该对象，误删除，更新数据库记录
    public fileprivate(set) var rowid: Int = -1
    
    public init() {}
    
    open class var filePath: String {
        Tiger.cacheDirectory + "shared.sqlite"
    }
    open class var tableName: String {
        return String(describing: self)
    }
    public static var dataOfDDLStatement: String {
        (["rowid integer primary key autoincrement"] + extraColumns).joined(separator: ", ")
    }
    /// 必须重写以下三个方法
    open class var extraColumns: [String] { [] }
    
    open var columnValues: KeyValuePairs<String, Binding?> { [:] }
    
    required public init?(row: [String: Binding]) {}
}
extension DBRecord {
    fileprivate var tableName: String {
        type(of: self).tableName
    }
}

extension DBCompatibility where Base: DBModel { }

extension DBCompatibility where Base: DBRecord {
    
    @discardableResult
    public func insert() -> Bool {
        let pairs = base.columnValues
        let keys = pairs.map(\.key).joined(separator: ", ")
        let values = pairs.map(\.value)
        let placholder = values.enumerated().map { "?\($0.offset + 1)" }.joined(separator: ", ")
        let T = Base.self
        let db = DBManager.db(for: T)
        return .create {
            try! db.update("insert or replace into \(T.tableName) (\(keys)) values (\(placholder));", values)
        }
    }
    
    @discardableResult
    public func delete() -> Bool {
        let T = Base.self
        let name = T.tableName
        let db = DBManager.db(for: T)
        let flag: Bool = .create {
            try db.execute("delete from \(name) where rowid = \(base.rowid);")
        }
        if flag {
            Self.resetReq(db, name)
        }
        return flag
    }
    
    @discardableResult
    public func update(_ columnValues: KeyValuePairs<String, Binding?>) -> Bool {
        let pairs = columnValues
        let values = pairs.map(\.value)
        let placeholder = pairs.enumerated().map { pair in
            "\(pair.element.key) = ?\(pair.offset + 1)"
        }.joined(separator: ", ")
        let db = DBManager.db(for: Base.self)
        return .create {
            try db.update("update \(Base.tableName) set \(placeholder) where rowid = \(base.rowid);", values)
        }
    }
    @discardableResult
    public func update(to model: Base) -> Bool {
        return update(model.columnValues)
    }
    
    public static var youngest: Base? {
        select("order by rowid desc limit 1").first
    }
    public static var oldest: Base? {
        select("order by rowid asc limit 1").first
    }
    
    public static func select(_ condition: String) -> [Base] {
        let T = Base.self
        let name = T.tableName
        let db = DBManager.db(for: T)
        let rows = try! db.query("select * from \(name) \(condition);")
        guard !rows.isEmpty else {
            return []
        }
        return rows.compactMap { row in
            guard let rowid = row["rowid"] as? Int else { return nil }
            guard let r = T.init(row: row) else {
                Tiger.trace("WARNING the rowid \(rowid) in table \(name) may be broken")
                return nil
            }
            r.rowid = rowid
            return r
        }
    }
    
    @discardableResult
    private static func resetReq(_ db: Database, _ name: String) -> Bool {
        guard let row = try? db.query("select count(rowid) as count from \(name);").first,
              let count = row["count"] as? Int,
              count == 0 else {
            return false
        }
        return .create {
            try db.resetReq(on: name)
        }
    }
    @discardableResult
    public static func delete() -> Bool {
        let T = Base.self
        let name = T.tableName
        let db = DBManager.db(for: T)
        let flag: Bool = .create {
            try db.execute("delete from \(name);")
        }
        try? db.resetReq(on: name)
        return flag
    }
    @discardableResult
    public static func drop() -> Bool {
        let T = Base.self
        let name = T.tableName
        let db = DBManager.db(for: T)
        return .create {
            try db.execute("drop table if exists \(name);")
        }
    }
}
extension DBCompatibility where Base: Collection, Base.Element: DBRecord {
    @discardableResult
    public func delete() -> Bool {
        let T = Base.Element.self
        let name = T.tableName
        let db = DBManager.db(for: T)
        let ids = base.map { "\($0.rowid)" }.joined(separator: ", ")
        let flag: Bool = .create {
            /*
             "delete from tiger where rowid in(\(ids));" 使用这种写法的话 in 和括号中加能不能加空格，
             "delete from tiger where (rowid in (\(ids)));"这种写法也是可以的
             */
            try db.execute("delete from \(name) where rowid in(\(ids));")
        }
        if flag {
            T.db.resetReq(db, name)
        }
        return flag
    }
    
    @discardableResult
    public func insert() -> Bool {
        let T = Base.Element.self
        let db = DBManager.db(for: T)
        let name = T.tableName
        return .create {
            try db.transaction { innerdb in
                for element in base {
                    let pairs = element.columnValues
                    let keys = pairs.map(\.key).joined(separator: ", ")
                    let values = pairs.map(\.value)
                    let placholder = values.enumerated().map { "?\($0.offset + 1)" }.joined(separator: ", ")
                    try innerdb.update("insert or replace into \(name) (\(keys)) values (\(placholder));", values)
                }
            }
        }
    }
    
    @discardableResult
    public func update(_ columnValues: KeyValuePairs<String, Binding?>) -> Bool {
        let T = Base.Element.self
        let db = DBManager.db(for: T)
        let name = T.tableName
        let pairs = columnValues
        let values = pairs.map(\.value)
        let placeholder = pairs.enumerated().map { pair in
            "\(pair.element.key) = ?\(pair.offset + 1)"
        }.joined(separator: ", ")
        return .create {
            try db.transaction { innerdb in
                for element in base {
                    try db.update("update \(name) set \(placeholder) where rowid = \(element.rowid);", values)
                }
            }
        }
    }
}

fileprivate enum DBManager {
    final class DBMetaData {
        let db: Database
        var tableRecord: [String: Bool] = [:]
        init(db: Database) {
            self.db = db
            let names = try? db.query("select name from sqlite_master where type = 'table';").compactMap {
                $0["name"] as? String
            }
            guard let names = names else { return }
            for table in names {
                tableRecord[table] = true
            }
        }
    }
    private static var cache: [String: DBMetaData] = [:]
    /// 保护 cache / tableRecord：二者非线程安全，queue_sync 重入快路径在部分 dispatch 边界
    /// 下无法保证互斥，并发写会触发 Dictionary duplicate-key 断言崩溃。
    /// 锁须在 queue_sync 内部获取，持锁期间 SQL 走快路径，避免与 queue.sync 死锁。
    private static let lock = NSRecursiveLock()
    
    fileprivate static func db<T: DBSupport>(for record: T.Type) -> Database {
        return Tiger.queue_sync {
            lock.lock()
            defer { lock.unlock() }
            return _db(for: record)
        }
    }
    private static func _db<T: DBSupport>(for record: T.Type) -> Database {
        let path = record.filePath
        let data = cache[path] ?? {
            let data = DBMetaData(db: try! Database(path: path))
            cache[path] = data
            return data
        }()
        let table = T.tableName
        if let v = data.tableRecord[table], v { return data.db }
        let keys = record.dataOfDDLStatement
        try! data.db.execute("create table if not exists \(record.tableName) (\(keys));")
        data.tableRecord[table] = true
        return data.db
    }
}


public enum JobHandlResult {
    case remove(_ info: Any)
    case forceRemove(_ error: Swift.Error)
    case retry(_ error: Swift.Error)
    case retryAfter(_ dealy: TimeInterval, _ error: Swift.Error)
}
public protocol JobHandleable: DBRecord {
    static func fetchBatchJobs() -> [Self]
    static func shouldDoJobs(_ jobs: [Self], completion: @escaping (Bool) -> Void)
    static func doJobs(_ jobs: [Self], for worker: Worker<Self>, completion: @escaping (JobHandlResult) -> Void)
    
    static func onFinishJobs(_ jobs: [Self], for worker: Worker<Self>, result: JobHandlResult)
}
public extension JobHandleable {
    static func shouldDoJobs(_ jobs: [Self], completion: @escaping (Bool) -> Void) {
        completion(Tiger.isNetworkReachable)
    }
    static func onFinishJobs(_ jobs: [Self], for worker: Worker<Self>, result: JobHandlResult) { }
}

public final class Worker<J: JobHandleable> {
    public private(set) var isWorking = false
    public private(set) var retryCount = 0
    public init() {}
    
    public func append(_ job: J) {
        Tiger.queue.async { [weak self] in
            job.db.insert()
            self?._awake()
        }
    }
    public func awake() {
        Tiger.queue.async { [weak self] in
            self?._awake()
        }
    }
    public func _awake() {
        if isWorking { return }
        isWorking = true
        let jobs = J.fetchBatchJobs()
        guard !jobs.isEmpty else {
            isWorking = false
            return
        }
        retryCount = 0
        tryRequest(jobs)
    }
    private func tryRequest(_ jobs: [J]) {
        J.shouldDoJobs(jobs) { [weak self] enable in
            Tiger.queue.async {
                guard enable else {
                    Tiger.trace("shouldDoJobs调用返回false")
                    self?.isWorking = false
                    return
                }
                self?.request(jobs)
            }
        }
    }
    
    private func request(_ jobs: [J]) {
        J.doJobs(jobs, for: self) { [weak self] result in
            Tiger.queue.async {
                if let this = self {
                    J.onFinishJobs(jobs, for: this, result: result)
                }
                switch result {
                case .remove, .forceRemove:
                    jobs.db.delete()
                    self?.goon()
                case .retry(let error):
                    self?.retryCount += 1
                    self?.tryRequest(jobs)
                case let .retryAfter(delay, error):
                    guard let _ = self else { return }
                    Tiger.queue.asyncAfter(deadline: .now() + delay) {
                        self?.retryCount += 1
                        self?.tryRequest(jobs)
                    }
                }
            }
        }
    }
    private func goon() {
        isWorking = false
        _awake()
    }
}
