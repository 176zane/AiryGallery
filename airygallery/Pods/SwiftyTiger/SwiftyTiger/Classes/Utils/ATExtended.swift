//
//  ATExtended.swift
//  SwiftyTiger
//
//  Created by 李阳 on 2024/4/24.
//

import Foundation

/// Type that acts as a generic extension point for all `ATExtended` types.
public struct ATExtension<ExtendedType> {
    /// Stores the type or meta-type of any extended type.
    public private(set) var type: ExtendedType

    /// Create an instance from the provided value.
    ///
    /// - Parameter type: Instance being extended.
    public init(_ type: ExtendedType) {
        self.type = type
    }
}

/// Protocol describing the `at` extension points for AT extended types.
public protocol ATExtended {
    /// Type being extended.
    associatedtype ExtendedType

    /// Static AT extension point.
    static var at: ATExtension<ExtendedType>.Type { get set }
    /// Instance AT extension point.
    var at: ATExtension<ExtendedType> { get set }
}

extension ATExtended {
    /// Static AT extension point.
    public static var at: ATExtension<Self>.Type {
        get { ATExtension<Self>.self }
        set {}
    }

    /// Instance AT extension point.
    public var at: ATExtension<Self> {
        get { ATExtension(self) }
        set {}
    }
}
