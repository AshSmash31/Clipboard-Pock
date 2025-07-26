//
//  clipBoardWidget.swift
//  Clipboard
//
//  Created by Akshat Nair on 7/25/25.
//  
//

import Foundation
import AppKit
import PockKit

class clipBoardWidget: PKWidget {
    
    static var identifier: String = "com.ash31.Clipboard"
    var customizationLabel: String = "Clipboard"
    var view: NSView!
    
    required init() {
        self.view = PKButton(title: "Clipboard", target: self, action: #selector(printMessage))
    }
    
    @objc private func printMessage() {
        NSLog("[clipBoardWidget]: Hello, World!")
    }
    
}
