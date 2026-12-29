//
//  KVStore.swift
//  SwiftyTiger
//
//  Created by 李阳 on 2024/4/25.
//

import Foundation
 


fileprivate enum _KVStore: DBSupport {
    static var tableName: String { "key_values" }
    static var dataOfDDLStatement: String {
        "key text primary key, data blob"
    }
}
 
public enum KVStore {
    private static var db: Database {
        _KVStore.ppDb
    }
    
    fileprivate static func trace(_ content: @autoclosure () -> String) {
        Tiger.logWay?.Func("[KV] \(content())")
    }
    @discardableResult
    public static func removeAll() -> Bool {
        .create {
            try db.execute("delete from key_values;")
        }
    }
    
    @discardableResult
    public static func remove(where cond: String) -> Bool {
        .create {
            try db.execute("delete from key_values where key \(cond);")
        }
    }
    @discardableResult
    public static func remove(key: String) -> Bool {
        remove(where: "= '\(key)'")
    }
    
    /**
     https://www.runoob.com/sqlite/sqlite-like-clause.html
     WHERE key LIKE '200%'    查找以 200 开头的任意值
     WHERE key LIKE '%200%'   查找任意位置包含 200 的任意值
     WHERE key LIKE '_00%'    查找第二位和第三位为 00 的任意值
     WHERE key LIKE '2_%_%'   查找以 2 开头，且长度至少为 3 个字符的任意值
     WHERE key LIKE '%2'      查找以 2 结尾的任意值
     WHERE key LIKE '_2%3'    查找第二位为 2，且以 3 结尾的任意值
     WHERE key LIKE '2___3'   查找长度为 5 位数，且以 2 开头以 3 结尾的任意值
     */
    @discardableResult
    public static func remove(keyLike like: String) -> Bool {
        remove(where: "like '\(like)'")
    }
    /**
     https://www.runoob.com/sqlite/sqlite-glob-clause.html
     WHERE SALARY GLOB '200*'    查找以 200 开头的任意值
     WHERE SALARY GLOB '*200*'    查找任意位置包含 200 的任意值
     WHERE SALARY GLOB '?00*'    查找第二位和第三位为 00 的任意值
     WHERE SALARY GLOB '2??'    查找以 2 开头，且长度为 3 个字符的任意值，例如，它可能匹配 "200"、"2A1"、"2B2" 等值。
     WHERE SALARY GLOB '*2'    查找以 2 结尾的任意值
     WHERE SALARY GLOB '?2*3'    查找第二位为 2，且以 3 结尾的任意值
     WHERE SALARY GLOB '2???3'    查找长度为 5 位数，且以 2 开头以 3 结尾的任意值
     */
    @discardableResult
    public static func remove(keyGlob glob: String) -> Bool {
        remove(where: "glob '\(glob)'")
    }
    
   @discardableResult
   public static func remove(keys: [String]) -> Bool {
       .create {
           let tmp = keys.map { "'\($0)'" }.joined(separator: ", ")
           try db.execute("delete from key_values where key in(\(tmp));")
       }
   }
    
    
    fileprivate static subscript(key: String) -> Data? {
        get {
            guard let res = try? db.query("select data from key_values where key = '\(key)';").first,
                  let data = res["data"] as? Data else { return nil }
            return data
        }
        set {
            guard let data = newValue else {
                remove(key: key)
                return
            }
            try? db.update("insert or replace into key_values (key, data) values (?1, ?2);", key, data)
        }
    }
    
    fileprivate static func getForKey<T: Decodable>(_ key: String) -> T? {
        guard let data: Data = Self[key] else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            trace("ERROR cann't decode to type \(type(of: T.self)) keyed \(key) with \(error)")
            return nil
        }
    }
    @discardableResult
    fileprivate static func setValue<T: Encodable>(_ value: T?, forKey key: String) -> Bool {
        do {
            let data = try value.map { try JSONEncoder().encode($0) }
            Self[key] = data
            return true
        } catch {
            trace("Error cann't encode \(value) to data keyed \(key) with error \(error)")
            return false
        }
    }
    
    public static subscript<T: Codable>(key: String) -> T? {
        get {
            getForKey(key)
        }
        set {
            setValue(newValue, forKey: key)
        }
    }
    public static subscript<T>(json key: String) -> T? {
        get {
            guard let data: Data = Self[key] else {
                return nil
            }
            do {
                return try JSONSerialization.jsonObject(with: data) as? T
            } catch {
                trace("ERROR cann't serialized to JSON keyed \(key) with \(error)")
                return nil
            }
        }
        set {
            guard let v = newValue else {
                remove(key: key)
                return
            }
            guard JSONSerialization.isValidJSONObject(v) else {
                trace("Error \(v) isn't a valid JSON object")
                return
            }
            do {
                let data = try Tiger.jsonData(v)
                Self[key] = data
            } catch {
                trace("Error cann't serialized \(v) to JSON data keyed \(key) with error \(error)")
            }
        }
    }
}
