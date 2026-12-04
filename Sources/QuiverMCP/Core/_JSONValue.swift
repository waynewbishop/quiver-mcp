// Copyright 2026 Wayne W Bishop. All rights reserved.
//
//
// Licensed under the Apache License, Version 2.0 (the "License"); you may not use this
// file except in compliance with the License. You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software distributed under
// the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF
// ANY KIND, either express or implied. See the License for the specific language governing
// permissions and limitations under the License.

import Foundation

/// Tells JSON booleans apart from JSON numbers in values that `JSONSerialization` decoded.
///
/// `JSONSerialization` hands back `true` and `1` as `NSNumber` values that both cast to
/// `Bool` and to `Int`. The server rejects a boolean where it expects a number, and a
/// number where it expects a boolean, so it checks the decoded type here rather than with
/// `as?`. Foundation on macOS and on Linux mark booleans differently, so each platform
/// has its own branch.
@_documentation(visibility: internal)
enum _JSONValue {

    /// Reports whether a decoded JSON value is `true` or `false`.
    /// - Parameter value: A value produced by `JSONSerialization`.
    /// - Returns: Whether the value came from a JSON boolean literal.
    static func isBoolean(_ value: Any) -> Bool {
        // Some Foundation versions hand back a Swift Bool instead of an NSNumber.
        if type(of: value) == Bool.self { return true }
        guard let number = value as? NSNumber else { return false }
        #if canImport(Darwin)
        // A JSON boolean decodes to the CFBoolean singleton.
        return CFGetTypeID(number) == CFBooleanGetTypeID()
        #else
        // JSON numbers decode as integer or double types, never as a char or Bool.
        let code = String(cString: number.objCType)
        return code == "c" || code == "B"
        #endif
    }

    /// Reads a decoded JSON number, rejecting booleans and non-numeric values.
    /// - Parameter value: A value produced by `JSONSerialization`.
    /// - Returns: The number as a `Double`, or nil when the value isn't a JSON number.
    static func number(_ value: Any) -> Double? {
        guard !isBoolean(value) else { return nil }
        if let number = value as? NSNumber { return number.doubleValue }
        if let number = value as? Double { return number }
        if let number = value as? Int { return Double(number) }
        return nil
    }

    /// Reads a decoded JSON boolean, rejecting numbers and other values.
    /// - Parameter value: A value produced by `JSONSerialization`.
    /// - Returns: The boolean, or nil when the value isn't a JSON boolean.
    static func boolean(_ value: Any) -> Bool? {
        guard isBoolean(value) else { return nil }
        if let flag = value as? Bool { return flag }
        return (value as? NSNumber)?.boolValue
    }
}
