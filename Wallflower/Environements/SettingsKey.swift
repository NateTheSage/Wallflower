//
//  SettingsKey.swift
//  Wallflower
//
//  Created by Thomas Ricouard on 09/08/2020.
//

import Foundation
import Backend

struct SettingsKey {
    static let subreddit_display_mode = "postDisplayMode"
    static let subreddit_defaut_sort_order = "defaultSortOrder"
    static let comments_default_sort_order = "defaultCommentsSortOrder"
    static let sidebar_enabled_section = "sidebarEnabledSections"
    /// Off by default: a preview fetches the linked page, which shows that site your IP address.
    static let link_previews_enabled = "linkPreviewsEnabled"
    /// Sort order of the home feed and group feeds.
    static let feed_sort_order = "feedSortOrder"
    /// Off by default: saving a post also downloads its images from sites other than Reddit,
    /// which shows those sites your IP address.
    static let save_external_media = LocalLibrary.saveExternalMediaKey
}
