//
//  SidebarViewModel.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 17/05/2021.
//

import Foundation
import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable, Equatable {
    case home, library, groups, subscription, recentlyVisited
    
    var id: String {
        rawValue
    }
    
    func title() -> String {
        switch self {
        case .home:
            return "Home"
        case .library:
            return "Library"
        case .groups:
            return "Groups"
        case .recentlyVisited:
            return "Recently Visited"
        case .subscription:
            return "Subscriptions"
        }
    }
}
