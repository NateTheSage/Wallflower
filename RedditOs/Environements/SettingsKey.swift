//
//  SettingsKey.swift
//  RedditOs
//
//  Created by Thomas Ricouard on 09/08/2020.
//

import Foundation

struct SettingsKey {
    static let subreddit_display_mode = "postDisplayMode"
    static let subreddit_defaut_sort_order = "defaultSortOrder"
    static let comments_default_sort_order = "defaultCommentsSortOrder"
    static let sidebar_enabled_section = "sidebarEnabledSections"
    /// Off by default: a preview fetches the linked page, which shows that site your IP address.
    static let link_previews_enabled = "linkPreviewsEnabled"
}
