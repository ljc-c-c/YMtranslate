//
//  Log.swift
//  YMtranslate iOS
//

import Foundation
import os

private let logger = Logger(subsystem: "com.ymtranslate.ios", category: "manga")

func logInfo(_ message: @autoclosure () -> String) {
    let text = message()
    logger.info("\(text, privacy: .public)")
}
