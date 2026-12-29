//
//  Lotties.swift
//  Toonpics
//
//  Created by 李阳 on 2022/7/28.
//

import Foundation
import SwifterKnife

enum Lotties {
    /// 删除等待页 Loading（含 images 序列帧）
    case deleteLoading
  
    /// AI 扫描页分类卡片分析中 Loading（含 images 序列帧）
    case scanLoading
    /// 首启引导 Lottie
    case firstLaunch
    /// 启动页底部 Loading
    case gcdloading
    /// 天空页整年扫描时的居中 Loading（含 images 序列帧）
    case skyScanLoading
    
    var folder: String {
        switch self {
        case .deleteLoading: return "deleteLoading"
        case .firstLaunch: return "firstLaunch"
        
        case .scanLoading: return "scanLoading"
        case .gcdloading: return "gcdloading"
        case .skyScanLoading: return "skyScanLoading"
        }
    }
    
    
    var jsonName: String {
        "data.json"
    }
    
    var matchTexts: [String] {
        switch self {
        case .firstLaunch: return ["AiryGallery can help you:",
                                   "Duplicate\\rCleanup",
                                   "Album\\rSorting",
                                   "Ready for a fresh start?\\rLet’s make your gallery feel like new!",
                                   "Edit and\\rCreate",
                                   "Favorite\\rCollection",
                                   "Space\\rSaver",
                                   "Free Up Space\\rKeep Your Favorites",
                                   "First loading, \\rplease do not exit"];
        default: return []
        }
    }
    
    var localizableKeyPre: String {
        switch self {
//        case .firstLaunch: return "first_launch_text"
        default: return ""
        }
    }
    
    var bundle: Bundle {
        if let bundlePath = Bundle.main.path(forResource: "Lottie", ofType: ""),
           let bundle = Bundle(path: bundlePath) {
            return bundle
        }
        return Bundle.main
    }
    
    var bundlePath: String? {
        bundle.url(forResource: folder, withExtension: nil)?.path
    }
    
    var lottieDocPath: String?  {
        bundlePath
    }
    
    var lottieJsonPath: String? {
        guard let bundlePath = bundlePath else {
            return nil
        }
       return "\(bundlePath)/\(jsonName)"
    }
    
    var desDocPath: String? {
        if let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            return documentsDirectory.path
        }
        return nil
    }
    
    var desLottieDocPath: String? {
        guard let desDocPath = desDocPath else {
            return nil
        }
        return "\(desDocPath)/\(folder)"
    }
    
    var desLottieJsonPath: String? {
        guard let desDocPath = desDocPath else {
            return nil
        }
        return "\(desDocPath)/\(folder)/\(jsonName)"
    }
    
    var path: String? {
        copyAndReplaceMatchTexts()
        
        switch self {
        case .firstLaunch:
            guard let documentDirectory = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)  else {
                return nil
            }
            let newFileURL = documentDirectory.appendingPathComponent("\(folder)/data.json").path
            return newFileURL
        default:
            guard let bundlePath = Bundle.main.path(forResource: "Lottie", ofType: ""),
                  let bundle = Bundle(path: bundlePath),
                  let animPath = bundle.path(forResource: "data" , ofType: "json", inDirectory: folder) else {
                return nil
            }
            return animPath
        }
    }
    
    @discardableResult
    func copyFolderFromBundleToDocuments(folderName: String) -> URL? {
        let fileManager = FileManager.default
        
        guard let bundlePath = Bundle.main.path(forResource: "Lottie", ofType: ""),
              let bundle = Bundle(path: bundlePath),
              let bundleURL = bundle.url(forResource: folderName, withExtension: nil) else {
            print("Failed to find folder \(folderName) in bundle.")
            return nil
        }
        
        do {
            // 获取应用的文档目录路径
            let documentDirectory = try fileManager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            let destinationURL = documentDirectory.appendingPathComponent(folderName)
            
            // 如果目标文件夹已经存在，删除它
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            
            // 复制整个文件夹
            try fileManager.copyItem(at: bundleURL, to: destinationURL)
            
            return destinationURL
        } catch {
            print("Error copying folder: \(error.localizedDescription)")
            return nil
        }
    }

    func replaceWord(in jsonFileName: String, oldWord: String, newWord: String) {
        // 获取当前的文件管理器
        let fileManager = FileManager.default
        
        // 获取应用的资源目录路径，取得 JSON 文件的完整路径
        guard let bundlePath = Bundle.main.path(forResource: "Lottie/\(jsonFileName)", ofType: ""),
              let bundle = Bundle(path: bundlePath),
              let fileURL = bundle.url(forResource: "data", withExtension: "json") else {
            print("Failed to find \(jsonFileName).json in bundle.")
            return
        }
        
        do {
            // 读取 JSON 文件的内容为字符串
            var jsonString = try String(contentsOf: fileURL, encoding: .utf8)
            
            // 进行单词替换
            jsonString = jsonString.replacingOccurrences(of: oldWord, with: newWord)
            
            // 获取应用的文档目录路径，用于保存修改后的文件
            let documentDirectory = try fileManager.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            let newFileURL = documentDirectory.appendingPathComponent("\(jsonFileName)/data.json")
            
            // 将修改后的字符串写入新的文件
            try jsonString.write(to: newFileURL, atomically: true, encoding: .utf8)
            print("Successfully replaced '\(oldWord)' with '\(newWord)' and saved to \(newFileURL.path)")
            
        } catch {
            print("Error: \(error.localizedDescription)")
        }
    }
    
    func copyAndReplaceMatchTexts() {
        guard matchTexts.count > 0 else { return }
        guard let lottieDocPath = lottieDocPath else { return }
        guard let lottieJsonPath = lottieJsonPath else { return }
        guard let desLottieDocPath = desLottieDocPath else { return }
        guard let desLottieJsonPath = desLottieJsonPath else { return }
        
        do {
            let fileManager = FileManager.default
            if !fileManager.fileExists(atPath: desLottieJsonPath) {
                fileManager.createFile(atPath: desLottieJsonPath, contents: nil)
                try fileManager.copyItem(atPath: lottieDocPath, toPath: desLottieDocPath)
            }
            var jsonString = try String(contentsOfFile: lottieJsonPath, encoding: .utf8)
            for (i, text) in matchTexts.enumerated() {
                if let range = jsonString.range(of: text, options: .backwards) {
//                    let key = "\(localizableKeyPre)\(i + 1)"
                    let key = text
                    jsonString.replaceSubrange(range, with: key.localized)
                }
            }
            try jsonString.write(toFile: desLottieJsonPath, atomically: true, encoding: .utf8)
        } catch {
            print("Error copying folder: \(error.localizedDescription)")
            return
            
        }
    }
}

import Lottie

extension LottieAnimationView {
    convenience init(lottie: Lotties) {
        // path 可能为空（资源缺失）；降级为空动画视图，避免强制解包崩溃
        if let path = lottie.path {
            self.init(filePath: path)
        } else {
            self.init()
        }
        contentMode = .scaleAspectFill
        backgroundColor = .clear
        loopMode = .loop
        backgroundBehavior = .pauseAndRestore
    }
}
