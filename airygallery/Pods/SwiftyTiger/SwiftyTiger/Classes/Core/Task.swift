//
//  Task.swift
//  SwiftyTiger
//
//  Created by liyang on 2024/4/8.
//

import Foundation

/*
 encrypt 加密
 decrypt 解密
 */


final class Task: DBRecord, CustomStringConvertible {
    let pn: Tiger.PN
    /// 事件名称
    var opcode: String?
    /// 明文
    let plaintext: String
    /// ciphertext 密文
    init(plaintext: String, pn: Tiger.PN) {
        self.pn = pn
        self.plaintext = plaintext
        super.init()
    }
    
    required public convenience init?(row: [String : Binding]) {
        guard let text = row["plaintext"]?.string,
              let pn: Tiger.PN = row["pn"]?.raw() else { return nil }
        self.init(plaintext: text, pn: pn)
        opcode = row["opcode"]?.string
    }
    var description: String {
        if let code = opcode, !code.isEmpty {
            return "统计\(pn) \(code) body:\(plaintext)"
        }
        return "统计\(pn) body:\(plaintext)"
    }
    
    override class var tableName: String {
        "tiger"
    }
    override class var extraColumns: [String] {
        ["pn integer", "opcode text", "plaintext text"]
    }
    override var columnValues: KeyValuePairs<String, Binding?> {
        ["pn": pn.rawValue,
         "opcode": opcode,
         "plaintext": plaintext]
    }
}
  

extension Task: JobHandleable {
    static func fetchBatchJobs() -> [Task] {
        Task.db.select("order by rowid asc limit 30")
    } 
    
    static func doJobs(_ jobs: [Task], for worker: Worker<Task>, completion: @escaping (JobHandlResult) -> Void) {
        let content = jobs.map(\.plaintext).joined(separator: ",")
        guard let body = Tiger.encrypt("[\(content)]"), !body.isEmpty else {
            completion(.retryAfter(30, Tiger.urlError("encrypt failed")))
            return
        }
        guard let baseUrl = URL(string: Tiger.serviceURL) else {
            completion(.retryAfter(30, Tiger.urlError("create request url failed")))
            return
        }
//        Tiger.trace("开始上传任务 \(jobs.map(\.rowid))")
        let url = baseUrl.appendingPathComponent("\(Int(Date().timeIntervalSince1970 * 1000))")
        var request = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body.data(using: .utf8)
        URLSession.shared.at_dataTask(with: request) { result in
            Tiger.queue.async {
                switch result {
                case .success(let (data, _)):
                    completion(.remove(data))
                case .failure(let failure):
                    if worker.retryCount >= 2 {
                        completion(.forceRemove(failure))
                    } else {
                        completion(.retryAfter(30, failure))
                    }
                }
            }
        }.resume()
    }
    
    static func onFinishJobs(_ tasks: [Task], for worker: Worker<Task>, result: JobHandlResult) {
        guard let f = Tiger.logWay?.Func else { return }
        switch result {
        case .remove(let info):
            let res = (info as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? "success"
            for task in tasks {
                f("[Tiger] \(task) 上传成功-\(res as NSString)")
            }
        case .forceRemove(let error):
            for task in tasks {
                f("[Tiger] \(task) 上传失败-\(error) 失败\(worker.retryCount + 1)次将移除")
            }
        case .retry: break
        case let .retryAfter(delay, error):
            for task in tasks {
                f("[Tiger] \(task) 上传失败-\(error) 重试次数\(worker.retryCount) \(delay)s后重试")
            }
        }
    }
}
