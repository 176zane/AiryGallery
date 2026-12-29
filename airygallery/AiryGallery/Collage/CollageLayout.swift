//
//  CollageLayout.swift
//  AiryGallery
//
//  拼图排版。每种张数对应一套归一化格子，逻辑与 tidyalbums 的 CollageLayout 一致。
//

import UIKit

struct CollageLayout {

    /// 每张图在拼图里的归一化区域，x/y/宽/高都是 0~1。
    let frames: [CGRect]

    /// 按容器大小和缝宽，算出每格的实际 frame。贴边的格子只扣半条缝，避免外圈被吃掉。
    func realFrames(in size: CGSize, spacing: CGFloat) -> [CGRect] {
        guard !frames.isEmpty, size.width > 0, size.height > 0 else { return [] }
        return frames.map { frame in
            let x = frame.origin.x * size.width + (frame.origin.x > 0.01 ? spacing / 2 : 0)
            let y = frame.origin.y * size.height + (frame.origin.y > 0.01 ? spacing / 2 : 0)
            let horizontalInset = (frame.origin.x > 0.01 && frame.maxX < 0.99) ? spacing : spacing / 2
            let verticalInset = (frame.origin.y > 0.01 && frame.maxY < 0.99) ? spacing : spacing / 2
            let width = frame.width * size.width - horizontalInset
            let height = frame.height * size.height - verticalInset
            return CGRect(x: x, y: y, width: max(width, 0), height: max(height, 0))
        }
    }

    /// 2~9 张的固定版式。少于 2 张按 2 张处理，多于 9 张按 9 张处理。
    static func layout(for count: Int) -> CollageLayout {
        switch min(max(count, 2), 9) {
        case 2:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 1, height: 0.5),
                CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
            ])
        case 3:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 0.5, height: 1),
                CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
            ])
        case 4:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
            ])
        case 5:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                CGRect(x: 0.5, y: 0, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0.5, y: 1.0 / 3, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0.5, y: 2.0 / 3, width: 0.5, height: 1.0 / 3)
            ])
        case 6:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0, y: 1.0 / 3, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0, y: 2.0 / 3, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0.5, y: 0, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0.5, y: 1.0 / 3, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0.5, y: 2.0 / 3, width: 0.5, height: 1.0 / 3)
            ])
        case 7:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 0, y: 1.0 / 3, width: 1, height: 1.0 / 3),
                CGRect(x: 0, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 1.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 2.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3)
            ])
        case 8:
            return CollageLayout(frames: [
                CGRect(x: 0, y: 0, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 1.0 / 3, y: 0, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 0, y: 1.0 / 3, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0.5, y: 1.0 / 3, width: 0.5, height: 1.0 / 3),
                CGRect(x: 0, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 1.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
                CGRect(x: 2.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3)
            ])
        default:
            var frames: [CGRect] = []
            for row in 0 ..< 3 {
                for column in 0 ..< 3 {
                    frames.append(CGRect(
                        x: CGFloat(column) / 3,
                        y: CGFloat(row) / 3,
                        width: 1.0 / 3,
                        height: 1.0 / 3))
                }
            }
            return CollageLayout(frames: frames)
        }
    }
}
